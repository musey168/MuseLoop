# MuseLoop 设计规范

## 0. 这份文档管什么

这份是 MuseLoop 桌面端的**视觉与交互规范**，供界面重做时逐条对照。

| 项 | 值 |
| --- | --- |
| 适用端 | macOS 桌面 App（SwiftUI / AppKit） |
| 结构与交互基准 | CAO Web UI 2.5.5 源码（`web/src`，只读参考，不做任何改动） |
| 颜色 / 形状 / 字体基准 | 旧 MuseLoop 主题系统（20 个命名主题 × 深浅两套，见第 2 节） |
| 品牌 | MuseLoop 品牌素材包 `brand/` |
| 主题 | 20 个命名主题，默认 Orchestrate；明暗默认**跟随系统**，设置里可切「跟随系统 / 浅色 / 深色」 |
| 字体 | Geist Sans → 系统回退（正文）、`ui-monospace`（等宽） |

三条硬约束：

1. **数值必须落到实现里**。本文件里的每个颜色、字号、间距、圆角都是确定值，不写「适当」「协调」「偏暖一点」。
2. **颜色与形状只有 token 一个来源**。token 由旧 MuseLoop 的调色板派生（第 2 节），实现里不许出现调色板之外的颜色值。
3. **界面里出现的每个状态都要有对应规格**。状态胶囊、空态、错误态、载入态、确认框都有明确写法，不靠临场发挥。

### 0.1 这份规范的来源

规范分两半，各有出处：

**结构与交互** —— CAO Web UI 2.5.5（`https://github.com/awslabs/cli-agent-orchestrator`，tag `v2.5.5`；本机只读副本 `/Users/csb/Desktop/museloop-ref`）：

- 页签骨架、面板密度、交互节奏、状态分类、键盘行为、图标语义。

**颜色、形状、字体、状态色** —— 旧 MuseLoop 主题系统（`https://github.com/musey168/MuseLoop-old`；本机已取到的源码副本 `/Users/csb/Desktop/museloop-tasks/old-theme/`）：

| 旧版源文件（本机副本） | 用途 |
| --- | --- |
| `packages/shared/theme/palettes.ts`（`packages_shared_theme_palettes.ts`） | 20 个命名主题，每个主题一套 `dark` + 一套 `light` 调色板，14 个角色 |
| `frontend/src/renderer/lib/theme-tokens.ts`（`frontend_src_renderer_lib_theme-tokens.ts`） | 从调色板派生 CSS token 的规则（shadcn 基座、状态色、品牌标、链接、终端 ANSI 槽） |
| `frontend/src/renderer/lib/theme-color.ts`（`packages_shared_theme_color.ts`） | OKLab 混色、alpha 追加、WCAG 对比度 |
| `frontend/src/styles/tokens.css`（`tokens.css`） | 圆角、控件高度、字体族、字距、阴影、滚动条 |
| `frontend/src/renderer/lib/theme.ts`（`frontend_src_renderer_lib_theme.ts`） | 主题偏好（跟随系统 / 浅色 / 深色）、主题选择、预览与切换 |
| `frontend/src/renderer/lib/apply-initial-theme.ts`（`frontend_src_renderer_lib_apply-initial-theme.ts`） | 启动即应用主题，避免首帧闪白 |
| `frontend/src/renderer/hooks/useFollowSystemTheme.ts`（`frontend_src_renderer_hooks_useFollowSystemTheme.ts`） | 跟随系统外观，含窗口聚焦与可见性回补 |
| `frontend/src/renderer/components/settings/ThemePaletteSwatch.tsx` | 主题选择器里的色板预览 |
| `desktop/swift/Sources/MuseLoopKit/ThemeController.swift`（`desktop_swift_Sources_MuseLoopKit_ThemeController.swift`） | macOS 有效外观（aqua / darkAqua）与系统强调色（`NSColor.controlAccentColor` → `#RRGGBB`）的桥 |

结论：**旧 MuseLoop 有啥做啥，本文件不再另立一套配色。** 上一版里的 `#0F0F14` 画布、自定四档表面阶梯、「深色是唯一主题」全部作废。

### 0.2 与其它文档的关系

- `docs/reference/ui-checklist.md` — 界面文件逐个对照 CAO 的清单，说的是「有没有这个功能」。
- `docs/reference/screenshot-comparison.md` — 人工截图对照步骤，说的是「怎么点」。
- 本文件 — 说「长什么样、尺寸多少、什么颜色」。

三者互补。重做界面时，先看本文件的 token，再照 checklist 找对应实现位置，最后按 screenshot-comparison 的步骤逐屏验收。

---

## 1. 设计原则

**原则一：密集但可读。**
一屏能看到的有效信息越多越好，但每一行都得看得清。做法是压行高、压内边距、用字重和颜色分层，不靠加大留白。列表行高 40px、卡片内边距 16px 是硬上限，不允许因为「显得空」而往上加。

**原则二：状态一眼可辨。**
任何时候，用户都能只靠颜色和圆点判断一个 agent 在干什么、在不在、是不是坏了。状态胶囊统一为「圆点 + 文案」两件套，文案必带（不能只有颜色），颜色只用第 2.4 节派生出来的状态色（`working` / `needs-you` / `validating` / `in-review` / `ready` / `merged` 等），语义随主题变。

**原则三：危险操作要确认，确认要具体。**
删 session、删 profile、关停 daemon、释放 worker 这类不可逆动作，一律走确认框。确认框必须写清「删的是什么」和「后果是什么」，必要时要求键入目标名字才放行，不给「一个通用的是/否弹窗」。

**原则四：键盘可达。**
页签 `Alt+1`–`Alt+9`/`Alt+0` 切换；`Esc` 关弹窗；`Tab` 顺序走完所有可交互元素；焦点环始终可见（2px 强调色，偏移 2px）。任何操作都不要求用户必须用鼠标。

**原则五：层级靠表面阶梯和发丝边框，浮层才用投影。**
层级由调色板的表面阶梯表达：`bg`（画布）→ `panel`（容器）→ `element`（内嵌、hover、选中）→ `popover`（浮层），再加 1px `border` 细线。投影只有 `--shadow-popover` 一档，且只允许出现在浮层上。

**原则六：颜色和形状只有一个来源。**
界面里不许写死颜色。所有颜色来自第 2 节的调色板派生 token，所有圆角、控件高度来自第 4 节。旧 MuseLoop 的 20 个主题都合法，用户换主题时界面必须整体换色而不是局部失配。

## 2. 颜色 token

颜色只有一条路径：

```
命名主题（20 个，每个有 dark / light 两套调色板）
        │  14 个角色：bg sidebar panel element text muted accent primary? red orange yellow green blue purple cyan
        ▼
派生 token（OKLab 混色 + WCAG 对比度算出来的具体 hex / #rrggbbaa）
        ▼
界面（只准用 token，不准写死颜色）
```

本节所有 hex 都是旧 MuseLoop 调色板里的原始值，派生值由这些值按 2.3 的规则算出。

### 2.1 调色板的 14 个角色

| 角色 | 含义 | 典型用在哪 |
| --- | --- | --- |
| `bg` | 主画布 | App 底色、滚动区底色、终端底色 |
| `sidebar` | 侧栏轨道；暗色下通常比 `bg` 更暗一档 | 左侧导航栏 |
| `panel` | 抬起的卡片与成组内容 | 卡片、面板、列表容器 |
| `element` | hover、选中、输入框等子表面 | 行 hover、输入框底、分段控件底 |
| `text` | 主文字 | 标题、正文 |
| `muted` | 次要文字；在 `bg` 上必须达到 WCAG AA | 说明、标签、元信息 |
| `accent` | 链接、焦点环、选中态、品牌标 | 焦点环、链接、品牌标 |
| `primary` | 主按钮底色；与 `accent` 不同时才有（如 Vercel 的白按钮） | 主按钮 |
| `red` `orange` `yellow` `green` `blue` `purple` `cyan` | 语义色相 | 状态色、图表、终端 ANSI |

`primary` 是可选角色：调色板没给时 `primary` 取 `accent`。

### 2.2 20 个主题 × 深浅两套

主题 id 就是持久化用的 `data-style-theme` 值，标签是界面里显示的名字。默认主题是 `orchestrate`。

#### 2.2.1 表面与文字

| 主题 | id | 暗色 `bg` | 暗色 `sidebar` | 暗色 `panel` | 暗色 `element` | 暗色 `text` | 暗色 `muted` | 暗色 `accent` | 亮色 `bg` | 亮色 `sidebar` | 亮色 `panel` | 亮色 `element` | 亮色 `text` | 亮色 `muted` | 亮色 `accent` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Orchestrate | `orchestrate` | `#1c1b1a` | `#151413` | `#252423` | `#2f2e2d` | `#f6f5f4` | `#a9a7a6` | `#338ad3` | `#fbfaf9` | `#f5f4f3` | `#ffffff` | `#f1f0ef` | `#121111` | `#5f5d5c` | `#338ad3` |
| Vercel | `vercel` | `#0a0a0a` | `#000000` | `#111111` | `#1f1f1f` | `#ededed` | `#a1a1a1` | `#52a8ff` | `#ffffff` | `#fafafa` | `#fafafa` | `#ebebeb` | `#171717` | `#666666` | `#0068d6` |
| GitHub | `github` | `#0d1117` | `#010409` | `#151b23` | `#262c36` | `#e6edf3` | `#9198a1` | `#4493f8` | `#ffffff` | `#f6f8fa` | `#f6f8fa` | `#eaeef2` | `#1f2328` | `#59636e` | `#0969da` |
| One | `one` | `#282c34` | `#21252b` | `#2c313a` | `#3a3f4b` | `#c8ccd4` | `#9da5b4` | `#61afef` | `#fafafa` | `#eaeaeb` | `#f2f2f2` | `#e5e5e6` | `#383a42` | `#696c77` | `#4078f2` |
| Catppuccin | `catppuccin` | `#1e1e2e` | `#181825` | `#24243a` | `#313244` | `#cdd6f4` | `#a6adc8` | `#cba6f7` | `#eff1f5` | `#e6e9ef` | `#f5f6f9` | `#dce0e8` | `#474a63` | `#696c81` | `#8839ef` |
| Tokyo Night | `tokyo-night` | `#1a1b26` | `#16161e` | `#1f2335` | `#292e42` | `#c0caf5` | `#9aa5ce` | `#7aa2f7` | `#e1e2e7` | `#d5d6db` | `#e9e9ed` | `#c4c8da` | `#153894` | `#50609d` | `#2e7de9` |
| Dracula | `dracula` | `#282a36` | `#21222c` | `#2e303e` | `#44475a` | `#f8f8f2` | `#a7acc8` | `#bd93f9` | `#fffbeb` | `#f5f0dc` | `#fffdf4` | `#ecead8` | `#1f1f1f` | `#6c664b` | `#644ac9` |
| Nord | `nord` | `#2e3440` | `#272c36` | `#343a47` | `#3b4252` | `#eceff4` | `#a5afc2` | `#88c0d0` | `#eceff4` | `#e5e9f0` | `#f4f6f9` | `#d8dee9` | `#2e3440` | `#4c566a` | `#5e81ac` |
| Gruvbox | `gruvbox` | `#282828` | `#1d2021` | `#32302f` | `#3c3836` | `#ebdbb2` | `#a89984` | `#83a598` | `#fbf1c7` | `#f2e5bc` | `#f9f5d7` | `#ebdbb2` | `#3c3836` | `#776a5f` | `#076678` |
| Rosé Pine | `rose-pine` | `#191724` | `#15131f` | `#1f1d2e` | `#26233a` | `#e0def4` | `#908caa` | `#c4a7e7` | `#faf4ed` | `#f4ede8` | `#fffaf3` | `#f2e9e1` | `#4f4a71` | `#706c89` | `#907aa9` |
| Solarized | `solarized` | `#002b36` | `#00212b` | `#04313c` | `#073642` | `#c5cdcd` | `#93a1a1` | `#268bd2` | `#fdf6e3` | `#eee8d5` | `#fefaf0` | `#eee8d5` | `#073642` | `#586e75` | `#268bd2` |
| Kanagawa | `kanagawa` | `#1f1f28` | `#16161d` | `#2a2a37` | `#363646` | `#dcd7ba` | `#a6a69c` | `#7e9cd8` | `#f2ecbc` | `#e7dba0` | `#f5f0cc` | `#e5ddb0` | `#424251` | `#6c695c` | `#4d699b` |
| VS Code | `vscode` | `#1f1f1f` | `#181818` | `#252526` | `#313131` | `#cccccc` | `#9d9d9d` | `#4daafc` | `#ffffff` | `#f8f8f8` | `#f8f8f8` | `#e5e5e5` | `#3b3b3b` | `#6e6e6e` | `#005fb8` |
| Monokai | `monokai` | `#2d2a2e` | `#221f22` | `#353236` | `#403e41` | `#fcfcfa` | `#a9a8a9` | `#ffd866` | `#faf4f2` | `#ede7e5` | `#fdf9f8` | `#e6e0de` | `#29242a` | `#706b6e` | `#cc7a0a` |
| Material | `material` | `#212121` | `#1a1a1a` | `#292929` | `#323232` | `#eeffff` | `#b0bec5` | `#80cbc4` | `#fafafa` | `#eeeeee` | `#ffffff` | `#e7e7e8` | `#37474f` | `#546e7a` | `#00897b` |
| Ayu | `ayu` | `#1f2430` | `#1c212b` | `#232834` | `#2d3443` | `#cccac2` | `#959ca8` | `#ffcc66` | `#fcfcfc` | `#f3f4f5` | `#ffffff` | `#e7eaed` | `#4e5357` | `#717479` | `#db780d` |
| Night Owl | `night-owl` | `#011627` | `#01111d` | `#0b2942` | `#1d3b53` | `#d6deeb` | `#8ca2b8` | `#82aaff` | `#fbfbfb` | `#f0f0f0` | `#ffffff` | `#e0e7ea` | `#403f53` | `#6a7179` | `#4876d6` |
| Everforest | `everforest` | `#2d353b` | `#232a2e` | `#343f44` | `#3d484d` | `#ddd0b4` | `#9da9a0` | `#a7c080` | `#fdf6e3` | `#efebd4` | `#f4f0d9` | `#e6e2cc` | `#414e56` | `#667465` | `#849700` |
| Vitesse | `vitesse` | `#121212` | `#0d0d0d` | `#181818` | `#232323` | `#dbd7ca` | `#959da5` | `#4d9375` | `#ffffff` | `#f7f7f7` | `#fafafa` | `#eeeeee` | `#393a34` | `#6b6b6b` | `#1c6b48` |
| Flexoki | `flexoki` | `#100f0f` | `#0a0909` | `#1c1b1a` | `#282726` | `#cecdc3` | `#878580` | `#da702c` | `#fffcf0` | `#f2f0e5` | `#fffefa` | `#e6e4d9` | `#100f0f` | `#6f6e69` | `#bc5215` |

#### 2.2.2 语义色相

| 主题 | 模式 | `red` | `orange` | `yellow` | `green` | `blue` | `purple` | `cyan` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Orchestrate | 暗 | `#ff6467` | `#f06445` | `#facc15` | `#4ade80` | `#60a5fa` | `#c084fc` | `#56b6c2` |
| Orchestrate | 亮 | `#e7000b` | `#c2412d` | `#ca8a04` | `#16a34a` | `#2563eb` | `#9333ea` | `#3d7a7a` |
| Vercel | 暗 | `#ff6166` | `#ff990a` | `#ffb224` | `#63c46d` | `#52a8ff` | `#bf7af0` | `#0ac7b4` |
| Vercel | 亮 | `#cb2a2f` | `#bd4b00` | `#a35200` | `#297a3a` | `#0068d6` | `#7d3cba` | `#067a6e` |
| GitHub | 暗 | `#f85149` | `#db6d28` | `#d29922` | `#3fb950` | `#58a6ff` | `#ab7df8` | `#39c5cf` |
| GitHub | 亮 | `#d1242f` | `#bc4c00` | `#9a6700` | `#1a7f37` | `#0969da` | `#8250df` | `#1b7c83` |
| One | 暗 | `#e06c75` | `#d19a66` | `#e5c07b` | `#98c379` | `#61afef` | `#c678dd` | `#56b6c2` |
| One | 亮 | `#e45649` | `#986801` | `#986801` | `#50a14f` | `#4078f2` | `#a626a4` | `#0184bc` |
| Catppuccin | 暗 | `#f38ba8` | `#fab387` | `#f9e2af` | `#a6e3a1` | `#89b4fa` | `#cba6f7` | `#94e2d5` |
| Catppuccin | 亮 | `#d20f39` | `#f15800` | `#c77800` | `#3d9d28` | `#1e66f5` | `#8839ef` | `#179299` |
| Tokyo Night | 暗 | `#f7768e` | `#ff9e64` | `#e0af68` | `#9ece6a` | `#7aa2f7` | `#bb9af7` | `#7dcfff` |
| Tokyo Night | 亮 | `#f42864` | `#b15c00` | `#8c6c3e` | `#587539` | `#2e7de9` | `#9854f1` | `#007197` |
| Dracula | 暗 | `#ff5555` | `#ffb86c` | `#f1fa8c` | `#50fa7b` | `#8be9fd` | `#bd93f9` | `#8be9fd` |
| Dracula | 亮 | `#cb3a2a` | `#a34d14` | `#846e15` | `#14710a` | `#036a96` | `#644ac9` | `#036a96` |
| Nord | 暗 | `#bf616a` | `#d08770` | `#ebcb8b` | `#a3be8c` | `#81a1c1` | `#b48ead` | `#8fbcbb` |
| Nord | 亮 | `#a5434c` | `#a3593b` | `#8a6d1f` | `#4f7a3a` | `#5e81ac` | `#8a5f82` | `#3b7f86` |
| Gruvbox | 暗 | `#fb4934` | `#fe8019` | `#fabd2f` | `#b8bb26` | `#83a598` | `#d3869b` | `#8ec07c` |
| Gruvbox | 亮 | `#9d0006` | `#af3a03` | `#b57614` | `#79740e` | `#076678` | `#8f3f71` | `#427b58` |
| Rosé Pine | 暗 | `#eb6f92` | `#ebbcba` | `#f6c177` | `#9ccfd8` | `#569fba` | `#c4a7e7` | `#9ccfd8` |
| Rosé Pine | 亮 | `#b4637a` | `#ca7672` | `#c77d00` | `#56949f` | `#286983` | `#907aa9` | `#56949f` |
| Solarized | 暗 | `#dc322f` | `#cb4b16` | `#b58900` | `#859900` | `#268bd2` | `#6c71c4` | `#2aa198` |
| Solarized | 亮 | `#dc322f` | `#cb4b16` | `#b28700` | `#839700` | `#268bd2` | `#6c71c4` | `#249d94` |
| Kanagawa | 暗 | `#e46876` | `#ffa066` | `#e6c384` | `#98bb6c` | `#7e9cd8` | `#957fb8` | `#7aa89f` |
| Kanagawa | 亮 | `#c84053` | `#cc6d00` | `#77713f` | `#6f894e` | `#4d699b` | `#624c83` | `#597b75` |
| VS Code | 暗 | `#f85149` | `#d18616` | `#cca700` | `#2ea043` | `#4daafc` | `#b180d7` | `#29b8db` |
| VS Code | 亮 | `#cd3131` | `#b5520a` | `#895503` | `#107c10` | `#005fb8` | `#8a46c9` | `#0e7490` |
| Monokai | 暗 | `#ff6188` | `#fc9867` | `#ffd866` | `#a9dc76` | `#78dce8` | `#ab9df2` | `#78dce8` |
| Monokai | 亮 | `#e14775` | `#e16032` | `#cc7a0a` | `#269d69` | `#1c8ca8` | `#7058be` | `#1c8ca8` |
| Material | 暗 | `#f07178` | `#f78c6c` | `#ffcb6b` | `#c3e88d` | `#82aaff` | `#c792ea` | `#89ddff` |
| Material | 亮 | `#e53935` | `#ee653f` | `#cd7e00` | `#779c3d` | `#6182b8` | `#7c4dff` | `#259fa7` |
| Ayu | 暗 | `#f28779` | `#ffad66` | `#ffd173` | `#d5ff80` | `#73d0ff` | `#dfbfff` | `#95e6cb` |
| Ayu | 亮 | `#e65050` | `#e0751e` | `#c68409` | `#74a000` | `#3198df` | `#a37acc` | `#2aa480` |
| Night Owl | 暗 | `#ef5350` | `#f78c6c` | `#ecc48d` | `#addb67` | `#82aaff` | `#c792ea` | `#7fdbca` |
| Night Owl | 亮 | `#de3d3b` | `#aa6c02` | `#b98900` | `#08916a` | `#288ed7` | `#994cc3` | `#28a197` |
| Everforest | 暗 | `#e67e80` | `#e69875` | `#dbbc7f` | `#a7c080` | `#7fbbb3` | `#d699b6` | `#83c092` |
| Everforest | 亮 | `#f85552` | `#e36c02` | `#bf8200` | `#849700` | `#3a94c5` | `#d964b5` | `#2b9f75` |
| Vitesse | 暗 | `#cb7676` | `#d4976c` | `#e6cc77` | `#4d9375` | `#6394bf` | `#d9739f` | `#5eaab5` |
| Vitesse | 亮 | `#ab5959` | `#a65e2b` | `#8c6a10` | `#1e754f` | `#296aa3` | `#a13865` | `#2f798a` |
| Flexoki | 暗 | `#d14d41` | `#da702c` | `#d0a215` | `#879a39` | `#4385be` | `#8b7ec8` | `#3aa99f` |
| Flexoki | 亮 | `#af3029` | `#bc5215` | `#ad8301` | `#66800b` | `#205ea6` | `#5e409d` | `#24837b` |

### 2.3 token 派生规则

派生规则来自旧 MuseLoop `theme-tokens.ts` / `theme-color.ts`，混色一律在 **OKLab** 空间做线性插值（不是 sRGB 直接混，sRGB 混出来会发灰）。记号：

- `mix(a, b, t)` = 在 OKLab 里从 `a` 往 `b` 走 `t`（`t` 是 `b` 的占比，0–1），结果取整到 `#rrggbb`。
- `fade(t)` = `mix(bg, text, t)`。
- `bright(c)` = 暗色下 `mix(c, #ffffff, 0.22)`，亮色下 `mix(c, text, 0.22)`。
- `on(fill)` = 按填充色的 WCAG 相对亮度选黑白：亮度阈值 `sqrt(0.05 × 1.05) − 0.05 + (1 − 自动值) × 0.22`，低于阈值取 `#ffffff`，否则取 `#000000`。
- `alpha(c, a)` = `#rrggbb` 后接两位十六进制 alpha（`a=0.09` → `17`）。

| token | 派生式 | 暗色（Orchestrate） | 亮色（Orchestrate） |
| --- | --- | --- | --- |
| `--background` | `bg` | `#1c1b1a` | `#fbfaf9` |
| `--foreground` | `text` | `#f6f5f4` | `#121111` |
| `--card` / `--card-foreground` | `panel` / `text` | `#252423` / `#f6f5f4` | `#ffffff` / `#121111` |
| `--popover` / `--popover-foreground` | 暗：`mix(panel, element, 0.6)`；亮：`mix(panel, #ffffff, 0.6)` / `text` | `#2b2a29` / `#f6f5f4` | `#ffffff` / `#121111` |
| `--primary` / `--primary-foreground` | `primary ?? accent` / `on(primary)` | `#e0dfde` / `#000000` | `#201f1e` / `#ffffff` |
| `--secondary` / `--secondary-foreground` | `element` / `text` | `#2f2e2d` / `#f6f5f4` | `#f1f0ef` / `#121111` |
| `--muted` / `--muted-foreground` | `element` / `muted` | `#2f2e2d` / `#a9a7a6` | `#f1f0ef` / `#5f5d5c` |
| `--accent` / `--accent-foreground` | `element` / `text`（注意：这是 shadcn 的「交互色」，不是品牌色） | `#2f2e2d` / `#f6f5f4` | `#f1f0ef` / `#121111` |
| `--border` | 暗：`alpha(text, 0.09)`；亮：`alpha(text, 0.11)` | `#f6f5f417` | `#1211111c` |
| `--input` | 暗：`alpha(text, 0.06)`；亮：`alpha(text, 0.07)` | `#f6f5f40f` | `#12111112` |
| `--ring` | `accent` | `#338ad3` | `#338ad3` |
| `--chart-1` … `--chart-5` | `fade(0.85)` / `fade(0.65)` / `fade(0.5)` / `fade(0.38)` / `fade(0.22)` | `#d1d0cf` / `#a2a1a0` / `#807f7e` / `#666564` / `#454443` | `#2e2d2d` / `#595858` / `#7c7b7a` / `#999897` / `#c1c0bf` |
| `--sidebar` / `--sidebar-foreground` | `sidebar` / `text` | `#151413` / `#f6f5f4` | `#f5f4f3` / `#121111` |
| `--sidebar-primary` / `--sidebar-accent` / `--sidebar-ring` | `primary` / `element` / `accent` | `#e0dfde` / `#2f2e2d` / `#338ad3` | `#201f1e` / `#f1f0ef` / `#338ad3` |
| `--color-text-passive` | `fade(0.62)` | `#9b9a99` | `#605f5e` |
| `--color-brand-logo` | `accent` | `#338ad3` | `#338ad3` |
| `--color-brand-logo-bright` | `bright(accent)` | 暗 `#66a4de` | 亮 `#2f6da3` |
| `--color-brand-logo-foreground` | `on(accent)` | `#ffffff` | `#ffffff` |
| `--color-text-markdown-link` / `-hover` | `accent` / `bright(accent)` | `#338ad3` / `#66a4de` | `#338ad3` / `#2f6da3` |
| `--destructive` / `--destructive-foreground` | 固定，不随主题变 | `#fb4934` / `#ffffff` | `#fb4934` / `#ffffff` |
| `--color-interactive-hover` | `color-mix(in oklch, foreground 4%, transparent)` | 前景 4% | 前景 4% |
| `--color-interactive-active` | `color-mix(in oklch, foreground 7%, transparent)` | 前景 7% | 前景 7% |

另两个主题的对照值，用来验证派生结果不是巧合：

| token | GitHub 暗色 | Vercel 亮色 |
| --- | --- | --- |
| `--background` | `#0d1117` | `#ffffff` |
| `--card` | `#151b23` | `#fafafa` |
| `--popover` | `#1f252e` | `#fdfdfd` |
| `--primary` / `--primary-foreground` | `#4493f8` / `#ffffff` | `#171717` / `#ffffff` |
| `--border` | `#e6edf317` | `#1717171c` |
| `--muted-foreground` | `#9198a1` | `#666666` |
| `--color-text-passive` | `#8a9097` | `#656565` |

命名主题的 CSS 选择器（旧版约定，桌面端照搬）：暗色是 `:root[data-style-theme="<id>"]`，亮色是 `:root[data-style-theme="<id>"][data-theme="light"]`，两条都比基础 `:root` 与 `:root[data-theme="light"]` 特异性高，所以加载顺序不影响结果。

### 2.4 状态色

状态色不从固定表里取，而是从当前调色板的色相派生，所以换主题时状态色一起变：

| 状态 | token | 派生式 | Orchestrate 暗色 |
| --- | --- | --- | --- |
| 进行中 | `--color-status-working` | `blue` | `#60a5fa` |
| 等你处理 | `--color-status-needs-you` | `orange` | `#f06445` |
| 校验中 | `--color-status-validating` | `mix(red, purple, 0.5)` | `#e07bb6` |
| 评审中 | `--color-status-in-review` | `mix(orange, yellow, 0.5)` | `#f89a39` |
| 就绪 | `--color-status-ready` | `green` | `#4ade80` |
| 已合入 | `--color-status-merged` | `purple` | `#c084fc` |

`validating` 特意用「红紫混合」而不是 `cyan`：调色板没有粉色角色，而 `cyan` 在 Dracula、Monokai 里等于 `blue`、在 Rosé Pine 里等于 `green`，用 `cyan` 会和 `working` / `ready` 撞色。

CAO 状态到 MuseLoop 状态的映射（文案与胶囊样式见第 6.3 节）：

| CAO 状态 | MuseLoop 状态 | 状态色 |
| --- | --- | --- |
| `PROCESSING` | 进行中（working） | `working` |
| `WAITING_USER_ANSWER` | 等你处理（needs-you） | `needs-you` |
| `VALIDATING` / 校验中 | 校验中（validating） | `validating` |
| `IN_REVIEW` | 评审中（in-review） | `in-review` |
| `COMPLETED` | 就绪（ready） | `ready` |
| `MERGED` | 已合入（merged） | `merged` |
| `IDLE` | 空闲 | `muted` |
| `ERROR` | 失败 | `red` |
| `STOPPED` | 已停止 | `muted` |
| 取不到 | 未知 | `muted` |

### 2.5 终端 ANSI 槽

终端配色也从调色板派生：

| token | 派生式 | Orchestrate 暗色 |
| --- | --- | --- |
| `--color-term-black` | `bg` | `#1c1b1a` |
| `--color-term-red` / `green` / `yellow` / `blue` / `magenta` / `cyan` | `red` / `green` / `yellow` / `blue` / `purple` / `cyan` | `#ff6467` / `#4ade80` / `#facc15` / `#60a5fa` / `#c084fc` / `#56b6c2` |
| `--color-term-white` | `muted` | `#a9a7a6` |
| `--color-term-bright-black` | `mix(muted, bg, 0.25)` | `#828180` |
| `--color-term-bright-red` … `-bright-white` | `bright(red)` … `bright(text)` | `#ff8a88` / `#7fe69d` / `#fbd869` / `#84bafd` / `#cea0fe` / `#80c6cf` / `#f6f5f4` |
| `--color-term-selection-dark` | `alpha(accent, 0.30)` | `#338ad34c` |
| `--color-term-selection-light` | `alpha(accent, 0.25)` | `#338ad340` |
| `--color-term-selection-inactive` | `alpha(muted, 0.20)` | `#a9a7a633` |
| `--color-term-selection-inactive-light` | `alpha(muted, 0.15)` | `#a9a7a626` |

`black` 槽等于画布色（终端背景融进画布），`white` 槽用 `muted`（不是纯白），这样亮色主题下终端文字仍然看得见。

### 2.6 主题偏好与切换

**明暗偏好**（跟随系统 / 浅色 / 深色）：

- 持久化键：`ao.theme`，取值 `system`（默认）/ `light` / `dark`。
- 解析规则：偏好是 `system` 时读 `matchMedia("(prefers-color-scheme: light)")`，命中取 `light`，否则 `dark`；偏好是 `light`/`dark` 时直接用。
- 落盘：`document.documentElement.dataset.theme = "light" | "dark"`，同时 `document.documentElement.style.colorScheme` 同步，保证原生滚动条与表单控件跟着变。
- 跟随系统时监听 `matchMedia` 的 `change`；窗口 `focus` 与 `visibilitychange` 时再复核一次（休眠或切后台期间可能漏掉变化）。
- macOS 侧由 `ThemeController` 把 `NSApp.effectiveAppearance`（`.aqua` / `.darkAqua`）映射成 `light` / `dark`，通过 `theme.changed` 事件推给页面；显式偏好则用 `webView.appearance = NSAppearance(named: .aqua / .darkAqua)` 强制，覆盖后页面不再跟随系统。
- 系统强调色：`NSColor.controlAccentColor` 转 `#RRGGBB`，写到 `--ml-accent`，同时把 `appearance` 写进 `data-ml-appearance`。

**主题选择**（20 个命名主题）：

- 持久化键：`ao.theme-style`，取值是 2.2 的主题 id，默认 `orchestrate`。
- 落盘：`document.documentElement.dataset.styleTheme = "<id>"`；选回默认主题时删掉这个属性，走基础 `:root` 变量。
- 主题菜单里可预览：预览期间挂 `data-theme-transition="active"`，冻结所有 `transition-colors`，避免调色板逐个元素渐变；预览结束两帧后再解冻。
- 主题色板预览用的是**调色板原始值**而不是 token（预览的主题通常不是当前主题），色块顺序固定：accent → red → orange → yellow → green → blue → purple，紧凑模式只取 accent / green / red。
- 切换主题必须整体换色：同一屏里不允许出现「一个元素还是上一个主题的旧色」。

### 2.7 危险与警告

破坏色是全主题共享的固定值，不随调色板变：

| 用途 | 值 |
| --- | --- |
| 危险主按钮底 | `#fb4934` |
| 危险文字 | `--destructive` `#fb4934` |
| 危险文字上的底 | `mix(background, destructive, 0.18)`（暗色 `#402621`、亮色 `#ffded7`） |
| 警告文字 | `--color-status-in-review`（`mix(orange, yellow, 0.5)`） |
| 警告底 | `mix(background, in-review, 0.18)`（暗色 `#3e3023`、亮色 `#fce9da`） |

## 3. 字体与字阶

### 3.1 字体族

字体族照旧 MuseLoop `tokens.css`：

| 用途 | 字体栈 | 说明 |
| --- | --- | --- |
| 正文与界面 | `var(--font-geist-sans), ui-sans-serif, system-ui, sans-serif` | Geist Sans 不内嵌字体文件，取不到时回退系统 sans |
| 等宽 | `ui-monospace, monospace` | 终端 id、路径、命令、代码 |
| 衬线 | `Georgia, "Times New Roman", Times, serif` | 仅长文阅读场景用 |

正文规则（照旧版）：

- `letter-spacing: -0.5px`（正文）；
- `font-feature-settings: "cv02", "cv03", "cv04", "cv11"`（Geist 的字形特性；系统回退字体不支持时自动忽略）；
- `code` / `pre` / `kbd` / `samp` / `.font-mono` / `.font-serif` 的 `letter-spacing` 回到 `normal`，等宽文本不加负字距；
- `button:not(:disabled)` 与 `[role="button"]` 用 `cursor: pointer`；`button` / `[role="button"]` 加 `user-select: none`。

### 3.2 字阶表

字号与字重的**最终值以旧 MuseLoop `tokens.css` 与实际界面为准**，本表给出的是命名与用途的约定，新增字阶要先改本表。

| token | 字号 | 行高 | 字重 | 字距 | 用途 |
| --- | --- | --- | --- | --- | --- |
| `display` | 28px | 34px | 600 | -0.2px | 页面主标题 |
| `title-lg` | 20px | 26px | 600 | -0.1px | 面板标题、弹窗标题 |
| `title` | 16px | 22px | 600 | 0 | 卡片标题、区块小标题 |
| `body` | 14px | 20px | 400 | 0 | 正文、列表主文案 |
| `body-sm` | 13px | 18px | 400 | 0 | 次要正文、表格单元 |
| `caption` | 12px | 16px | 400 | 0 | 元信息、时间戳、字段名 |
| `micro` | 11px | 14px | 500 | 0.2px | 大写分区标签（`SESSIONS (3)`） |
| `button` | 13px | 16px | 500 | 0 | 按钮文字 |
| `mono` | 13px | 20px | 400 | 0 | terminal id、路径、命令、代码 |
| `mono-sm` | 12px | 16px | 400 | 0 | 版本号、哈希、键值对的值 |

补充规则：

- 大写标签用 `micro` + `letter-spacing: 0.2px`，只用于分区标题（`SESSIONS`、`SERVER`），不用于正文。
- 数字与 ID 一律用 `mono`/`mono-sm`，包括 terminal id、session 名、路径、耗时。
- 正文里不加粗；强调靠换成 `text` 色或加粗 600 二选一，不叠加颜色强调和加粗。
- 单行省略用尾部 `…`，多行最多 3 行后省略（`-webkit-line-clamp: 3`）。

## 4. 间距与圆角

### 4.1 间距（4px 基数）

| token | 值 | 用在哪 |
| --- | --- | --- |
| `space-1` | 4px | 图标与文字之间、圆点与文案之间 |
| `space-2` | 8px | 紧凑控件内边距、chip 之间 |
| `space-3` | 12px | 控件内边距、列表行内元素间距 |
| `space-4` | 16px | 卡片内边距、面板内边距 |
| `space-5` | 20px | 卡片之间的间距 |
| `space-6` | 24px | 内容区上下边距、区块之间 |
| `space-8` | 32px | 大区块之间 |
| `space-10` | 40px | 页面级留白 |
| `space-12` | 48px | 空态上下留白 |

### 4.2 圆角

圆角照旧 MuseLoop `tokens.css`（`--radius` 是根，其它都是它的派生）：

| token | 值 | 用在哪 |
| --- | --- | --- |
| `--radius` | `0.625rem`（10px） | 基础圆角，容器与卡片的默认取值 |
| `--radius-md` | `calc(var(--radius) * 0.8)`（8px） | 紧凑元素、浮层行 |
| `--radius-control` | `10px` | 按钮、输入框、下拉等控件 |
| `--radius-overlay-row` | `var(--radius-md)`（8px） | 菜单/浮层里的行 |
| `--radius-overlay` | `calc(var(--radius-overlay-row) + 5px)`（13px） | 菜单、下拉、tooltip 这类浮层容器 |
| `--radius-dialog` | `14px` | 对话框、确认框、面板级浮层 |

规则：控件用 `--radius-control`（10px）；列表行、标签等紧凑元素用 `--radius-md`（8px）；浮层容器用 `--radius-overlay`（13px）；对话框用 `--radius-dialog`（14px）；卡片与大容器用 `--radius`（10px）。不使用胶囊圆角做主按钮。

### 4.3 控件高度

| token | 值 | 用在哪 |
| --- | --- | --- |
| `--size-control-md` | `28px` | 行内控件、工具条按钮、分段控件项 |
| `--size-control-form` | `32px` | 表单控件（输入框、下拉、开关行） |

### 4.4 阴影

| token | 值 | 用在哪 |
| --- | --- | --- |
| `--shadow-popover` | `0 4px 12px -4px oklch(0 0 0 / 14%)`（等价 `rgba(0,0,0,0.14)`） | 浮层：下拉、菜单、tooltip、popover |

阴影只有这一档。浮层必须同时带 1px `border`，否则在浅色主题下会糊在背景里。

## 5. 层级与深度

表面阶梯直接来自调色板的角色，不另立表面表：

| 层级 | 表面 token | 来源 | 边框 | 投影 | 用在哪 |
| --- | --- | --- | --- | --- | --- |
| L0 画布 | `--background` | `bg` | 无 | 无 | 页面底、滚动区、终端底 |
| L1 侧栏 | `--sidebar` | `sidebar` | 1px `--border` | 无 | 左侧导航栏 |
| L2 容器 | `--card` | `panel` | 1px `--border` | 无 | 卡片、面板、列表容器 |
| L3 内嵌 | `--secondary` / `--muted` | `element` | 1px `--border` | 无 | 表单区、详情区、行 hover、选中态底 |
| L4 浮层 | `--popover` | `mix(panel, element, 0.6)`（暗）/ `mix(panel, #ffffff, 0.6)`（亮） | 1px `--border` | `--shadow-popover` | 菜单、下拉、tooltip、popover、对话框 |

规则：

- 阶梯**不许跳级**。画布上的容器用 `--card`，`--card` 里再套一层用 `--secondary`（`element`），浮层用 `--popover`。
- 边框统一 1px `--border`（暗色是文字色 9% alpha，亮色 11%）。只有「输入框聚焦」允许 2px，且必须同时换成 `--ring` 色。
- 投影只出现在 L4，且必须搭配 1px 边框。L0–L3 一律不投影。

焦点环：`outline: 2px solid var(--ring)`（`--ring` = 调色板 `accent`），`outline-offset: 2px`，圆角随元素圆角。焦点环画在元素外侧，不占布局空间。

滚动条：沿用旧版 `tokens.css` 的**隐藏滚动条**做法——`html, body { -ms-overflow-style: none; scrollbar-width: none; }` 且 `::-webkit-scrollbar { display: none; }`；需要可视滚动条的区域用 macOS 覆盖式滚动条（`overlay`），不自定义滑块颜色。

## 6. 组件规格

本节只写 token 名，不写色值。颜色一律查第 2 节；圆角与控件高度查第 4 节。

### 6.1 App 外壳

```
┌──────────────────────────────────────────────┐
│ Header  56px                                 │  --background + 1px --border 下边框
│ [logo 32] MuseLoop          3 sessions  Live │
├──────────────────────────────────────────────┤
│ Tab bar 44px                                 │  --background + 1px --border 下边框
│ [Home][Profiles][Agents]...                  │
├──────────────────────────────────────────────┤
│ Content  max-width 1280, padding 24/24       │  --background
└──────────────────────────────────────────────┘
```

**Header（高 56px）**

- 底色 `--background`，下边框 1px `--border`。不用毛玻璃（桌面端没有滚动内容透出，省一层合成开销）。
- 左：logo 32×32（用 `brand/assets/icons/museloop-app-icon-1024.png` 缩放），与标题间距 12px；标题 `title-lg` 20px/600 `--foreground`。
- 右：session 计数 `caption` 12px `--muted-foreground`（形如 `3 sessions`），与连接状态间距 16px。
- 连接状态：图标 14px + 文案 `caption` 12px。在线用 `--color-status-ready`（即调色板 `green`），离线用 `--destructive`；文案照写 `Live` / `Offline`，不只给图标。

**Tab bar（高 44px）**

- 容器：`--background` 底 + 1px `--border` 下边框；内边距 `8px 24px`；按钮之间间距 4px。
- 页签按钮：内边距 `8px 16px`，圆角 `--radius-md` 8px，字号 `body` 14px/500，图标 16px + 文字间距 8px。
- 未选中：`--muted-foreground`，hover 时文字变 `--foreground`、底色 `--secondary`。
- 选中：底色 `--primary`，文字 `--primary-foreground`，圆角 `--radius-md` 8px。选中态只靠底色与文字色区分，不加装饰性投影。
- 徽章：页签右侧计数胶囊，高 18px，内边距 `0 6px`，圆角 9999px，字号 11px。选中态用 `--primary-foreground` 20% alpha 底，未选中用 `--secondary`。
- 快捷键：tooltip 显示 `Alt+1` … `Alt+9`，`Alt+0` 固定给最后一个页签。页签超过 10 个时，多出来的排到第二行，不隐藏。
- 导航锁：保存进行中时，除当前页签外全部置灰（`--muted-foreground` + 禁用手型），并给出 tooltip「先完成或取消当前保存」。

**内容容器**

- 最大宽度 1280px 居中（对应 CAO 的 `max-w-7xl`），左右内边距 24px，上下内边距 24px。
- 全屏页（终端分屏）例外：铺满视口，padding 16px/12px，不居中。

**Snackbar**

- 固定右下角，距右 16px、距下 16px；内边距 `12px 16px`；圆角 `--radius-control` 10px；1px `--border`；`--shadow-popover`。
- 三种类型：`success` 底 `--color-status-ready` / 边 `--border` / 图标 `checkmark.circle.fill`；`error` 底 `--destructive` / 边 `--border` / 图标 `xmark.circle.fill`；`info` 底 `--color-status-working` / 边 `--border` / 图标 `info.circle.fill`。
- 图标 18px，文字 `body` 14px `--primary-foreground`，最多两行，3 秒后自动消失。

### 6.2 卡片

- 底色 `--card`，边框 1px `--border`，圆角 `--radius` 10px，内边距 16px。
- 卡片标题：`title` 16px/600 `--foreground`，左侧可带 15px 图标（`--muted-foreground`）；标题行与内容间距 8px。
- 卡片右上角可放状态或版本号：`mono-sm` 12px `--muted-foreground`。
- hover：边框不变、底色不变；可点击的卡片加 `cursor: pointer`，hover 时底色升到 `--secondary`。
- 卡片之间间距 16px；网格布局 `gap: 16px`。

### 6.3 状态胶囊

结构固定为「圆点 + 文案」，任何状态都不能只显示圆点。

- 尺寸：高 20px，内边距 `0 8px`，圆角 9999px，圆点 8×8 居左，圆点与文字间距 6px。
- 底色用该状态色的 18% 弱底（`mix(background, 状态色, 0.18)`），边框用 `--border`（1px），文字用该状态色本身，字号 12px/500。
- 颜色取第 2.4 节的状态 token（`--color-status-working` / `needs-you` / `validating` / `in-review` / `ready` / `merged`），换主题时状态色随之改变。
- `working`（处理中）的圆点带脉冲动画（1.2s 循环，opacity 1 → 0.35 → 1）。其余状态不动画。
- 文案：Idle / Working / Needs You / Validating / In Review / Ready / Merged / Error / Stopped / Unknown；中文界面用「空闲 / 处理中 / 待输入 / 校验中 / 评审中 / 就绪 / 已合入 / 失败 / 已停止 / 未知」。
- 同一行里胶囊不超过 8 个，超出换行。

### 6.4 按钮

统一高度 `--size-control-form` 32px（行内小控件 `--size-control-md` 28px），圆角 `--radius-control` 10px，内边距 `0 12px`，字号 `button` 13px/500，图标 14px 与文字间距 6px。

| 类型 | 底色 | 文字 | 边框 | hover | active |
| --- | --- | --- | --- | --- | --- |
| 主 | `--primary` | `--primary-foreground` | 无 | `bright(primary)` | `mix(primary, foreground, 0.12)` |
| 次 | `--secondary` | `--foreground` | 1px `--border` | `--muted` | `--popover` |
| 幽灵 | 透明 | `--foreground` | 无 | `--secondary` | `--muted` |
| 危险 | `--destructive` | `--destructive-foreground` | 无 | `bright(destructive)` | `mix(destructive, foreground, 0.12)` |
| 危险幽灵 | 透明 | `--destructive` | 1px `--border` | 危险弱底 | 危险弱底 |

规则：

- 一屏之内主按钮只允许一个（表单提交除外）。次要动作一律用次按钮或幽灵按钮。
- 禁用态：整体 `opacity: 0.40`，且不可点击（不能用只改颜色糊弄）。
- 所有按钮都有 `:focus-visible` 焦点环。
- 破坏性动作不用主按钮配色，用「危险」或「危险幽灵」，且按钮文案要写成动词短语（「删除 session」「关闭 daemon」），不写「确定」。

### 6.5 列表行

- 行高 40px（双行 52px），横向内边距 12px，纵向 8px；行之间 1px `--border` 分隔线（容器级，不给每行画框）。
- 主文案 `body` 14px `--foreground`；次要文案 `caption` 12px `--muted-foreground`；ID/路径用 `mono-sm` 12px `--muted-foreground`。
- hover：底色 `--secondary`，无位移。
- 选中：底色 `--secondary`，左边框 2px `--ring`，右侧元素保持原样。
- 行尾操作按钮：默认隐藏（`opacity: 0`），行 hover 或该行被选中时显示（`opacity: 1`），避免列表出现一排按钮。
- 列表容器：`--card` + 1px `--border` + 圆角 `--radius` 10px，超出部分内部滚动。

### 6.6 表单控件

| 控件 | 高度 | 内边距 | 底色 | 边框 | 圆角 | 字号 |
| --- | --- | --- | --- | --- | --- | --- |
| 单行输入 | 32px（`--size-control-form`） | `0 12px` | `--secondary` | 1px `--border` | 10px | 13px |
| 多行文本域 | 最小 96px | `8px 12px` | `--secondary` | 1px `--border` | 10px | 13px |
| 下拉选择 | 32px | `0 32px 0 12px` | `--secondary` | 1px `--border` | 10px | 13px |
| 开关 | 36×20 | — | 关 `--muted` / 开 `--primary` | 无 | 9999px | — |
| 复选框 | 16×16 | — | 未选透明 / 选中 `--primary` | 1px `--border` | 4px | — |
| 滑块 | 轨道 4px | — | 轨道 `--border` / 填充 `--primary` | — | 9999px | — |

- 占位符文字 `--color-text-passive`（`mix(bg, text, 0.62)`）。
- 聚焦：边框换成 `--ring`（1px，不加粗）+ 2px 焦点环。
- 报错：边框 `--destructive`，下方 4px 处一行 `caption` 12px `--destructive` 的错误说明，不只把边框变红。
- 字段标签在控件上方，`caption` 12px `--muted-foreground`，与控件间距 6px。
- 表单分区之间间距 24px，分区之间用 1px `--border` 分隔。

### 6.7 空态 / 错误态 / 载入态

**空态**：垂直居中，图标 32px `--muted-foreground`，主文案 `title` 16px `--foreground`，副文案 `body-sm` 13px `--muted-foreground`（最多两行），可选一个主按钮。上下留白 48px。列表为空时用 24px 留白，不用 48px。

**错误态**：容器底用危险弱底（`mix(background, destructive, 0.18)`），边框 1px `--border`，圆角 `--radius-control` 10px，内边距 12px；图标 `exclamationmark.triangle.fill` 16px `--destructive`；标题 `body` 14px/600 `--destructive`；正文 `caption` 12px `--foreground`；右上一个「重试」次按钮。HTTP 错误要显示状态码。

**载入态**：优先用骨架屏——`--secondary` 的块 + 1.5s 的 opacity 0.5→1 呼吸动画，形状与真实内容一致。短于 200ms 的操作不显示载入态。按钮内联载入用 14px 的 `arrow.triangle.2.circlepath` 旋转图标，文案换成进行时（「正在删除…」）。

### 6.8 对话框与确认框

- 遮罩：暗色 `rgba(0,0,0,0.60)`、亮色 `rgba(0,0,0,0.40)`，覆盖全窗。
- 容器：`--popover`，1px `--border`，圆角 `--radius-dialog` 14px，`--shadow-popover`；宽 480px（确认框）/ 800px（输出查看器）/ 最大 90% 视口高。
- 头部：内边距 `24px 24px 16px`；40×40 圆角 `--radius` 10px 的图标底（危险用危险弱底 + `--destructive`，警告用警告弱底 + `--color-status-in-review`）；标题 `title-lg` 20px/600 `--foreground`；说明 `body-sm` 13px `--foreground`；右上角关闭按钮 16px 图标、`--muted-foreground`→hover `--foreground`。
- 详情表：内嵌 `--secondary` 容器，内边距 12px，每行「标签 `caption` `--muted-foreground` / 值 `mono-sm` `--foreground`」，两列对齐。
- 打字确认：危险操作可要求键入目标名，输入框等宽字体，确认按钮在输入不匹配时 `opacity 0.40` 禁用。
- 底部动作区：`--secondary` 底 + 顶部 1px `--border`，内边距 `16px 24px`，按钮右对齐、间距 12px。默认焦点落在「取消」。
- `Esc` 关闭；点击遮罩关闭；危险操作的确认框点遮罩**也**关闭（确认框是一次性动作，不需要二次确认）。

### 6.9 终端面板

- 底色 `--background`（终端 black 槽等于画布色，终端与画布融在一起），边框 1px `--border`。
- 头部高 40px：`--background` 底 + 下边框；左侧终端图标 16px `--ring`、terminal id 用 `mono-sm` 12px `--foreground`、provider 标签 `caption` 12px `--muted-foreground` 配 `--secondary` 底 + 4px 圆角；右侧关闭按钮。
- 终端正文字号 13px，行高 1.2，等宽字体，ANSI 色板取第 2.5 节的 `--color-term-*` 槽。
- 分屏时每个面板之间 8px 间隙，各自圆角 `--radius-control` 10px。
- 终端区不放浮动按钮，所有操作（输入、发送）在面板头部或底部固定条。

### 6.10 徽章与计数

- 计数徽章（页签上、卡片右上）：高 18px，内边距 `0 6px`，`caption` 12px/500，圆角 9999px。
- 状态徽章（就绪/失败等）按第 6.3 节走状态胶囊。
- 计数徽章超过 99 显示 `99+`。
- 徽章底色只用三档：`--secondary`（中性）、`--primary`（强调/高对比）、状态色弱底（状态）。不用渐变。

### 6.11 Tooltip

- 延迟 400ms 出现，悬停移开 100ms 消失。
- 底色 `--popover`，1px `--border`，圆角 `--radius-overlay` 13px，内边距 `6px 8px`，`caption` 12px `--foreground`，`--shadow-popover`。
- 最大宽 240px，超出换行。快捷键提示写成 `Alt+3`（等宽字体）。
- 禁用态元素也要能出 tooltip（用外层包裹）。

## 7. 页签布局骨架

MuseLoop 有 13 个页签。下面逐个写清骨架，参照 CAO 对应面板的密度。

### 7.1 会话（Home）

参照 CAO `DashboardHome`。自上而下：

1. **状态汇总条**：`--card` 卡片，内边距 16px，一行横排每个状态「8px 圆点 + 计数 + 状态名」，间距 12px；`working`（处理中）的圆点带脉冲。
2. **筛选条**：一行，`--card` 卡片 + 1px `--border`，内边距 12px。内含 agent 类型下拉、状态下拉、排序切换（图标按钮，带 `ArrowDownUp` 语义，切换后 `title` 文案更新为「按最近活动排序」）。
3. **会话卡片列表**：每个 session 一张 `--card` 卡片。卡片头一行：session 名 `title` 16px/600 `--foreground`（等宽）+ 右侧状态胶囊；卡片体是 terminal 行（见 6.5），每行左侧 agent 名 14px、右侧相对时间 `caption` 12px `--muted-foreground`（格式照 CAO：`just now` / `5m ago` / `2h 30m ago` / `3d 4h ago`）。
4. **展开的 terminal 详情**：卡片内下沉一块 `--secondary`，含 terminal 列表与「打开终端」「查看输出」「待输入」三个动作按钮。
5. **底部小卡片行**：健康卡（Server）与 Fleet 卡并排，各占一半宽，各自带一个 15px 图标 + 标题 + 版本号（`mono-sm`）。

### 7.2 Profiles

参照 CAO `ProfilesPanel`。左列表 + 右详情的两栏布局：

- 栏宽比 `minmax(260px, 1fr) : 2fr`，间距 16px。
- 左栏：`--card` 卡片，顶部搜索框（左侧 9px 处一个 16px 放大镜图标，文字左内边距 36px），下面是可滚动列表，每项 40px 行。
- 右栏：`--card` 卡片，标题 `title-lg`，下面是 profile 名（等宽 `title`）、职责说明、能力标签（`--radius-md` 8px 圆角，`--secondary` 底 + `caption` 12px）。
- 顶部操作区：左「从模板安装」（次按钮）、右「新建 profile」（主按钮）。

### 7.3 Agents（派活）

参照 CAO `AgentPanel`。上下两块 `--card` 卡片：

1. **选 agent**：卡片头是 `SESSIONS (3)` 这类大写标签（`micro` 11px/500 `--muted-foreground` + 字距 0.2px）+ 右侧一个 48px 宽的 provider 下拉。列表项是可点选的 40px 行，选中行用 `--secondary` + 2px 左强调边。
2. **派活表单**：profile 下拉（宽 192px）、任务文本域、工作目录输入（等宽字体）、参数区（每项一个 `--secondary` 小卡）。
3. **动作按钮**：主按钮「派活」在表单底部右侧；旁边「优雅退出」「关闭终端」用次按钮；删除用危险幽灵按钮。提交中主按钮变灰并显示旋转图标。

### 7.4 Flows

参照 CAO `FlowsPanel`。上方一行：新建 flow 的主按钮（占满左栏宽度）。下方左右两栏 `20rem : minmax(0, 1fr)`，间距 24px：

- 左栏：flow 列表卡（`--card`），每项两行——flow 名 `body` 14px + cron 表达式 `mono-sm` 12px `--muted-foreground`；右侧一个开关（开=`--primary`）。
- 右栏：flow 详情卡，含描述、启用状态、来源、删除按钮（危险幽灵）。

### 7.5 Settings

参照 CAO `SettingsPanel`。单列卡片，最大宽 720px。

- 每个设置项一行：左「名称 `body` 14px `--foreground` + 说明 `caption` 12px `--muted-foreground`」两行文本，右侧控件（输入框 260px 宽 / 开关）。
- 分区之间 1px `--border` 分隔线，分区间距 24px。
- 顶部一个「保存」主按钮，保存后右下角 snackbar 提示。没有改动时按钮禁用。

### 7.6 Memory

参照 CAO `MemoryPanel`。顶部一行：视图模式切换（`--secondary` 底 + 1px `--border` 的分段控件，整组圆角 8px，当前项底 `--muted`）、搜索框（宽 288px，等宽字体）。下面：

- 列表视图：`--card` 卡片，每条记忆一行（左侧内容 `body` 14px，右侧来源与时间 `caption`）。
- 图谱视图：全屏 `--background` 底，节点用 8px 圆点 + `--muted` 底标签，边 `--border`。
- 导出按钮放在卡片右上角（次按钮 + 向下箭头图标）。

### 7.7 Workflows

参照 CAO `WorkflowsPanel`。左列表 + 右详情，栏宽 `20rem : minmax(0, 1fr)`，间距 24px。

- 左栏：新建 workflow 的主按钮 + 运行列表（`--card` 卡，每项两行：workflow 名 `body` 14px + 相对时间 `caption`）。
- 右栏：
  - **运行详情**：高 40px 头（workflow 名 `title` 17px/600 `--foreground` + 右侧状态胶囊），下面分三块——参数区（键值对，等宽）、事件流（垂直时间线，每步 32px 一行，左侧 8px 状态点 + 连线 1px `--border`）、产物区（文件列表，每行 `mono-sm` + 大小 + 下载按钮）。
  - **事件流**：左列步骤名与状态点，右列时间戳 `mono-sm`，失败的步骤行展开显示 stderr（`--background` 代码块）。
  - **回放**：底部一条控制条——播放/暂停按钮、进度条（`--ring` 填充）、速度选择（1× / 2× / 4×）。回放中的事件行用 `--secondary` 高亮。

### 7.8 Plugins

参照 CAO `PluginsPanel`。顶部一个搜索 + 来源过滤；下面每插件一张 `--card` 卡片：

- 头一行：插件名 `title` 16px/600（等宽）+ 来源标签 `--radius-md` + 右侧校验结果胶囊（通过=`ready`，失败=`red`）。
- 体：能力描述 `body-sm`、版本 `mono-sm` `--muted-foreground`、入口点列表（每行 `mono-sm`）。
- 底部操作：删除用危险幽灵按钮，删除走第 6.8 节的确认框。

### 7.9 Workspace（分屏）

参照 CAO `WorkspacePanel`。**不走 1280px 居中列**，铺满视口：

- 左栏宽 256px，`--card` 底 + 右侧 1px `--border`，内含 `SESSIONS (n)` 大写标签与会话列表。
- 右侧主区是分屏网格，列数 1–3 可切，格间 8px；每格是第 6.9 节的终端面板；空格子显示居中的加号虚线框（`--border` 1px 虚线、圆角 8px、`--muted-foreground` 文字「打开终端」）。
- 顶部一条 40px 工具条：左是布局切换图标（1 列 / 2 列 / 3 列），右是「关闭面板」。

### 7.10 MuseLoop 额外页

**系统页（System）** — 九个子区用顶部一行分段选择器切换：命令 / 信息 / 健康 / 运维 / fleet / shell / 环境变量 / 配置 / 启动决定。

- 运维区的每个危险动作一个 `--card` 卡片：标题 `title` 16px、说明 `caption`、右侧一个危险按钮；执行结果贴在卡片下方 `--background` 代码块里，`mono-sm` 12px，带退出码。
- 只读命令区：命令列表每行 `mono-sm` 等宽命令 + 右侧「复制」幽灵图标按钮。
- 失败时**退出码与 stderr 原文都要摆出来**，不吞掉（这是 #51 静默失败专项的口径）。

**机器（Machines）** — 表格形态：列宽分别为 名称（1fr）/ 状态（96px）/ 地址（200px）/ 最近活动（120px）/ 操作（120px）。行高 44px。名称用等宽字体。操作列两个图标按钮（连接、重命名），删除走确认框。

**模板（Templates）** — 卡片网格，3 列（窗口宽 < 1100px 时 2 列，< 760px 时 1 列），格间 16px。每张卡：图标 32px + 名称 `title` 16px + 描述 `body-sm` 两行 + 底部「安装」次按钮。

**执行与文件（Toolbox）** — 左右分栏 320px : 1fr。

- 左栏是文件树：目录与文件用 14px，目录用 `chevron.right` 前缀（展开时转 `chevron.down`），行高 28px，选中行 `--secondary`。
- 右栏上半是命令输入区（多行文本域 + 「运行」主按钮），下半是输出区 `--background` 代码块，等宽 13px。
- 写文件（保存、上传）走确认框。

**Fleet** — 上半 Fleet 状态卡（broker 名、live 数、cleanup pending 数、状态直方图小胶囊），下半 worker 列表（表格：名称、节点、状态胶囊、最近心跳、释放按钮）。

---

## 8. 图标映射

统一用 SF Symbols，线宽、尺寸按上下文。默认 16px 线性（`regular`），状态图标可填色（`.fill`）。CAO 的 lucide 图标是语义参考，MuseLoop 用等价 SF Symbol。

### 8.1 页签

| 页签 | CAO lucide | SF Symbol | 尺寸 |
| --- | --- | --- | --- |
| 会话 | `Home` | `house` | 16 |
| Profiles | `Package` | `shippingbox` | 16 |
| Agents（派活） | `Bot` | `cpu` | 16 |
| Flows | `Clock` | `clock` | 16 |
| Settings | `Settings` | `gearshape` | 16 |
| Memory | `Brain` | `brain` | 16 |
| Workflows | `Workflow` | `arrow.triangle.branch` | 16 |
| Plugins | `Puzzle` | `puzzlepiece.extension` | 16 |
| 分屏（Workspace） | `PanelsTopLeft` | `rectangle.split.2x2` | 16 |
| 模板 | — | `square.stack.3d.down.right` | 16 |
| 系统页 | — | `terminal` | 16 |
| 机器 | — | `desktopcomputer` | 16 |
| 执行与文件 | — | `folder` | 16 |
| Fleet | — | `network` | 16 |

### 8.2 动作与状态

| 语义 | SF Symbol | 尺寸 |
| --- | --- | --- |
| 新建 / 添加 | `plus` | 14 |
| 删除 | `trash` | 14 |
| 编辑 | `pencil` | 14 |
| 关闭 | `xmark` | 14 |
| 确认 / 完成 | `checkmark` | 14 |
| 确认（圆） | `checkmark.circle.fill` | 18 |
| 失败（圆） | `xmark.circle.fill` | 18 |
| 信息 | `info.circle.fill` | 18 |
| 警告 | `exclamationmark.triangle.fill` | 16 |
| 搜索 | `magnifyingglass` | 14 / 16 |
| 刷新 | `arrow.clockwise` | 14 |
| 复制 | `doc.on.doc` | 14 |
| 载入中 | `arrow.triangle.2.circlepath` | 14 |
| 连接 | `wifi` | 14 |
| 断开 | `wifi.slash` | 14 |
| 发送 | `paperplane.fill` | 14 |
| 终端 | `terminal` | 16 |
| 服务器 | `server.rack` | 15 |
| 活动 | `waveform.path.ecg` | 15 |
| 展开 / 收起 | `chevron.right` / `chevron.down` | 12 |
| 排序 | `arrow.up.arrow.down` | 14 |
| 过滤 | `line.3.horizontal.decrease.circle` | 14 |
| 播放 / 暂停 / 停止 | `play.fill` / `pause.fill` / `stop.fill` | 14 |
| 下载 | `arrow.down.circle` | 14 |
| 上传 | `arrow.up.circle` | 14 |
| 可见性 | `eye` / `eye.slash` | 14 |
| 外部链接 | `arrow.up.forward.app` | 14 |
| 锁 | `lock.shield` | 14 |
| 文件 | `doc.text` | 14 |
| 收件箱 | `envelope` | 14 |
| 用户 | `person.2` | 14 |
| 退出 | `rectangle.portrait.and.arrow.right` | 14 |

规则：同一语义在任何页面用同一个符号（删除永远是 `trash`）。图标按钮必须带 tooltip。图标颜色跟随所在文字色，不单独给图标染色，只有状态图标例外（用语义色）。

---

## 9. Do & Don't

**Do**

1. 颜色只从 token 取，token 只从第 2 节的调色板派生；换主题时整个界面一起换色。
2. 明暗默认跟随系统，设置里可以显式选浅色或深色；主题可以从 20 个命名主题里任选。
3. 每个状态胶囊都带文案，不允许只有颜色。
4. 行高压到 40px、卡片内边距压到 16px，一屏多放信息而不是多放留白。
5. 破坏性动作走确认框，确认框写清删的是什么、后果是什么，必要时要求打字确认。
6. 所有交互元素都支持键盘操作，焦点环 2px `--ring` 偏移 2px。
7. 数字、ID、路径、命令、耗时统一等宽字体（`ui-monospace` 12–13px）。
8. 表格与列表用容器级分隔线（1px `--border`），不给每一行单独画框。
9. 错误信息必须带 HTTP 状态码、退出码或 stderr 原文，不做「操作失败」了事。
10. 空态给图标 + 一句话 + 可选的一个动作按钮，不堆三行说明。
11. 骨架屏的形状与真实内容一致，避免加载完布局跳一下。
12. 同一屏只允许一个主按钮，其余动作降级为次按钮或幽灵按钮。
13. 主题切换在首帧之前就应用（启动即写 `data-theme` 与 `data-style-theme`），不许出现闪白或闪黑。

**Don't**

1. 不写死颜色。不许出现调色板与 token 之外的 hex、rgb、颜色名。
2. 不自己另立一套「MuseLoop 专属配色」；旧 MuseLoop 的 20 个主题就是全部可选范围。
3. 不在同一个界面里混用两个主题的调色板，也不做「部分区域不跟随主题」。
4. 不跳表面阶梯（画布上直接放 `--popover`）。
5. 不用强调色当卡片底色或大面积背景。
6. 不用胶囊形主按钮，不用纯黑 `#000000` 当画布（画布是调色板的 `bg`）。
7. 不在列表里常驻一排操作按钮，操作按钮在 hover / 选中时才出现。
8. 不同时上两个彩色强调。
9. 不用纯文字猜状态颜色，必须圆点 + 文案两件套。
10. 不隐藏错误信息，不把失败折叠成一句「出错了」。
11. 不在按钮里塞超过 4 个字的中文（「立即同步配置」→「同步」）。
12. 不为装饰加渐变。
13. 不在 loading 时清空已有数据，刷新要保留旧内容直到新内容到位。
14. 不给 L0–L3 的容器加投影，浮层投影只用 `--shadow-popover` 一档。

## 10. 验收清单

判断「像了」的唯一标准：与 CAO Web UI 2.5.5 的对应屏**并排截图逐屏对照**。步骤见 `docs/reference/screenshot-comparison.md`。

### 10.1 全局（每屏都查）

- [ ] 页面上所有颜色都能追到第 2 节的某个 token；没有任何写死的色值。
- [ ] 切到亮色主题后没有残留的深色块（反过来也没有残留的浅色块）。
- [ ] 换 20 个主题中的任意一个，整屏换色且没有「某个元素还是旧主题颜色」。
- [ ] 明暗默认跟随系统；在系统外观变化时界面跟着变。
- [ ] 设置里可以显式选浅色 / 深色 / 跟随系统，且选择被记住。
- [ ] Header 高 56px，logo 32px，右侧 session 数与 Live/Offline 都带文字。
- [ ] 页签选中态是 `--primary` 底 + `--primary-foreground` 字，未选中是 `--muted-foreground` 字。
- [ ] 内容区最大宽 1280px 居中，左右内边距 24px。
- [ ] 焦点环是 2px `--ring` 半透明环，偏移 2px。
- [ ] 正文是 Geist Sans（缺失时系统 sans），ID 与命令是 `ui-monospace`。
- [ ] 没有浅色残留，没有投影滥用的卡片。

### 10.2 逐屏对照点

| 屏 | 对照 CAO | 必须一致的点 |
| --- | --- | --- |
| 会话 | `DashboardHome` | 状态汇总条的数字与顺序、筛选条的三件套、相对时间格式（`just now` / `5m ago` / `2h 30m ago` / `3d 4h ago`）、底部 Server + Fleet 两张卡 |
| Profiles | `ProfilesPanel` | 左列表右详情的 1:2 栏宽、搜索框左侧图标、模板安装与新建两个按钮的位置 |
| Agents | `AgentPanel` | 上选下派的两块结构、provider 下拉宽度、动作按钮的按钮配色层级 |
| Flows | `FlowsPanel` | 左列表右详情的 20rem 分栏、开关位置、cron 表达式用等宽字体 |
| Settings | `SettingsPanel` | 名称 + 说明在左、控件在右、每行 44px 高的节奏、外观与主题选择项在设置里可见 |
| Memory | `MemoryPanel` | 视图切换分段控件、搜索框宽度、图谱视图的深底 |
| Workflows | `WorkflowsPanel` | 左列表右详情的 20rem 分栏、事件流时间线的点位与连线、运行详情头部的状态胶囊位置 |
| Plugins | `PluginsPanel` | 卡片头的名称 + 来源标签 + 校验结果胶囊三件套位置 |
| 分屏 | `WorkspacePanel` | 左栏 256px、格间 8px、面板头部 40px |
| 系统页 | — | 危险动作一卡一按钮、执行结果贴代码块、退出码可见 |
| 机器 | — | 表格列宽固定、状态列 96px、操作列 120px |
| 模板 | — | 3 列网格、卡片 16px 间距、安装按钮在卡片底部 |
| 执行与文件 | — | 左 320px 文件树 + 右命令/输出两段、输出用等宽字体 |

### 10.3 交互对照点

- [ ] `Alt+1`–`Alt+9`、`Alt+0` 依次切到可见页签，顺序与屏幕上从左到右一致。
- [ ] 弹窗里 `Esc` 关闭、点遮罩关闭、默认焦点在「取消」。
- [ ] 危险确认框里键入目标名不一致时确认按钮禁用。
- [ ] 保存进行中时页签导航被锁，且未选中页签置灰。
- [ ] 状态为「处理中」的圆点有脉冲动画，其余没有。
- [ ] 列表行的操作按钮在 hover / 选中时才出现。
- [ ] snackbar 三种类型颜色正确，3 秒自动消失。
- [ ] 主题菜单里每个主题有色板预览（accent + 状态色相），预览结束回到原主题且没有过渡闪烁。

### 10.4 量化门槛

以下为硬指标，不达标即视为未完成：

| 项 | 门槛 |
| --- | --- |
| 写死颜色 | 0 处（界面代码里搜不到 hex / rgb / 颜色名） |
| 主题 | 20 个命名主题，每个都有深浅两套；明暗可跟随系统 |
| 表面档数 | 恰好 4 档（`background` / `card` / `element` / `popover`）+ `sidebar` |
| 字号种类 | 不超过 10 种（本文第 3.2 节列全） |
| 圆角种类 | 6 种（`--radius` 10px / `--radius-md` 8px / `--radius-control` 10px / `--radius-overlay-row` 8px / `--radius-overlay` 13px / `--radius-dialog` 14px） |
| 阴影 | 只有 `--shadow-popover` 一档，只出现在浮层 |
| 控件高度 | 行内 28px（`--size-control-md`）/ 表单 32px（`--size-control-form`） |
| 行高 | 列表行 40px / 双行 52px / 设置项 44px / 终端头 40px |
| 焦点环 | 所有可交互元素 Tab 走一遍，焦点环全部可见 |

## 11. 与 CAO 的差异与理由

| 项 | CAO 2.5.5 | MuseLoop | 理由 |
| --- | --- | --- | --- |
| 结构 | 页签、面板、密度、交互节奏 | 照抄 | 界面重做的目标是「像 CAO」 |
| 主色 | emerald `#059669` / `#10b981` | 随主题：每个调色板自己的 `accent` / `primary` | 用户要求照旧 MuseLoop 做，旧版是 20 主题制，不存在唯一主色 |
| 主题 | 单主题 | 20 个命名主题 × 深浅两套，默认 Orchestrate，明暗跟随系统 | 旧 MuseLoop 的既有能力，直接继承 |
| 状态色 | `cao-success` `#34d399` / `cao-info` `#60a5fa` / `cao-accent` `#c084fc` / `cao-warning` `#fbbf24` / `cao-danger` `#f87171` | 从调色板色相派生（`working`=blue、`needs-you`=orange、`validating`=mix(red,purple,0.5)、`in-review`=mix(orange,yellow,0.5)、`ready`=green、`merged`=purple） | 状态色必须跟着主题走，否则换主题后状态语义会脱节 |
| 表面阶梯 | Tailwind gray-900/800/700 承担多档 | 调色板的 `bg` / `panel` / `element` / `popover` 四档 | 旧版已成型，直接照搬 |
| 边框 | Tailwind `border` | `--border` = 文字色 9%（暗）/ 11%（亮）alpha | 随主题自适应，深浅都看得见 |
| 焦点环 | `outline: 2px solid #059669` | `2px solid var(--ring)`（= 调色板 `accent`） | 焦点环用主题强调色，跟主题走 |
| 字体 | 系统 sans | Geist Sans → 系统回退 + `ui-monospace` | 旧版 tokens.css 已定 |
| 圆角 | Tailwind `rounded-*` | `--radius` 10px / `--radius-control` 10px / `--radius-overlay` 13px / `--radius-dialog` 14px | 旧版 tokens.css 已定 |
| 阴影 | 少量 `shadow-lg` | 只有 `--shadow-popover`（`0 4px 12px -4px rgba(0,0,0,0.14)`） | 旧版只有一档浮层阴影 |

## 12. 实施约束

- 本文件只定义视觉与交互，**不含**数据模型、接口、状态机；那些在各自的 spec 里。
- 主题目录（20 个命名主题 × 深浅两套）与派生规则最终要落到 `app/Sources/MuseLoopKit/` 的主题常量表里，视图只读常量，不在视图里写死颜色值。
- 新增颜色、新增字号、新增圆角都要先改本文件，再改代码——本文件是 token 的唯一出处。
- 本文件里没写到的界面细节，实现时可以自由发挥；一旦定下来并被两处以上使用，就要补回本文件。

---

## 附：参考来源

| 来源 | 用途 |
| --- | --- |
| **旧 MuseLoop 主题系统**（`https://github.com/musey168/MuseLoop-old`，本机副本 `/Users/csb/Desktop/museloop-tasks/old-theme/`） | **颜色、形状、字体、状态色的唯一出处** |
| ├ `packages/shared/theme/palettes.ts` | 20 个命名主题的深浅两套调色板（14 个角色） |
| ├ `frontend/src/renderer/lib/theme-tokens.ts` | token 派生规则、主题 CSS 选择器、主题样式表注入 |
| ├ `frontend/src/renderer/lib/theme-color.ts` | OKLab 混色、alpha 追加、WCAG 对比度、色距 |
| ├ `frontend/src/styles/tokens.css` | 圆角、控件高度、字体族、字距、阴影、滚动条隐藏 |
| ├ `frontend/src/renderer/lib/theme.ts` | 主题偏好存储、解析、应用、预览与切换过渡 |
| ├ `frontend/src/renderer/lib/apply-initial-theme.ts` | 启动即应用主题，避免首帧闪白 |
| ├ `frontend/src/renderer/hooks/useFollowSystemTheme.ts` | 跟随系统外观（媒体查询 + 聚焦/可见性复核） |
| ├ `frontend/src/renderer/components/settings/ThemePaletteSwatch.tsx` | 主题色板预览的取色与排布 |
| └ `desktop/swift/Sources/MuseLoopKit/ThemeController.swift` | macOS 有效外观与系统强调色（`#RRGGBB`）桥接 |
| CAO Web UI 2.5.5（`https://github.com/awslabs/cli-agent-orchestrator`，本机副本 `/Users/csb/Desktop/museloop-ref`）`web/src/App.tsx`、`index.css`、`tailwind.preset.cjs`、`components/StatusBadge.tsx`、`status.generated.ts`、`components/DashboardHome.tsx` 及各面板 | 结构骨架、密度、交互节奏、状态分类、键盘行为 |
| `brand/assets/mascot-tokens.json` | 品牌资产清单 |

配色一律以旧 MuseLoop 调色板为准；CAO 与其它设计参考只取结构与交互规则，不取配色。

