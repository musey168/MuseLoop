# MuseLoop 设计规范

## 0. 这份文档管什么

这份是 MuseLoop 桌面端的**视觉与交互规范**，供界面重做时逐条对照。

| 项 | 值 |
| --- | --- |
| 适用端 | macOS 桌面 App（SwiftUI / AppKit） |
| 视觉基准 | CAO Web UI 2.5.5 源码（`web/src`，只读参考，不做任何改动） |
| 质感参考 | Linear / Cursor / Anthropic / Claude / GitHub / Vercel 的设计规范，**只取规则不取配色** |
| 品牌 | MuseLoop 品牌素材包 `brand/`，强调色 `#3659DD` |
| 主题 | 深色单主题，**不做浅色模式** |
| 字体 | SF Pro（系统）+ SF Mono（等宽） |

三条硬约束：

1. **数值必须落到实现里**。本文件里的每个颜色、字号、间距、圆角都是确定值，不写「适当」「协调」「偏暖一点」。
2. **CAO 的结构照抄，CAO 的配色不照抄**。布局骨架、密度、交互节奏跟 CAO 2.5.5 一致；主色从 emerald 换成 MuseLoop 蓝。
3. **界面里出现的每个状态都要有对应规格**。状态胶囊、空态、错误态、载入态、确认框都有明确写法，不靠临场发挥。

### 0.1 与其它文档的关系

- `docs/reference/ui-checklist.md` — 界面文件逐个对照 CAO 的清单，说的是「有没有这个功能」。
- `docs/reference/screenshot-comparison.md` — 人工截图对照步骤，说的是「怎么点」。
- 本文件 — 说「长什么样、尺寸多少、什么颜色」。

三者互补。重做界面时，先看本文件的 token，再照 checklist 找对应实现位置，最后按 screenshot-comparison 的步骤逐屏验收。

---

## 1. 设计原则

**原则一：密集但可读。**
一屏能看到的有效信息越多越好，但每一行都得看得清。做法是压行高、压内边距、用字重和颜色分层，不靠加大留白。列表行高 40px、卡片内边距 16px 是硬上限，不允许因为「显得空」而往上加。

**原则二：状态一眼可辨。**
任何时候，用户都能只靠颜色和圆点判断一个 agent 在干什么、在不在、是不是坏了。状态胶囊统一为「圆点 + 文案」两件套，文案必带（不能只有颜色），颜色只用第 2.3 节定义的七个语义色。

**原则三：危险操作要确认，确认要具体。**
删 session、删 profile、关停 daemon、释放 worker 这类不可逆动作，一律走确认框。确认框必须写清「删的是什么」和「后果是什么」，必要时要求键入目标名字才放行，不给「一个通用的是/否弹窗」。

**原则四：键盘可达。**
页签 `Alt+1`–`Alt+9`/`Alt+0` 切换；`Esc` 关弹窗；`Tab` 顺序走完所有可交互元素；焦点环始终可见（2px 强调色 50% 透明，偏移 2px）。任何操作都不要求用户必须用鼠标。

**原则五：层级靠表面阶梯和发丝边框，不靠投影。**
深色界面里投影几乎看不出差别，层级用「亮一档的表面 + 1px 发丝线」表达。全局只有弹窗、snackbar、下拉菜单三处允许用投影，且必须搭配边框。

---

## 2. 颜色 token

所有颜色写死为 hex 或 rgba，不使用颜色名字。命名规则：`surface-N` 越大越靠近用户（越亮），`hairline-N` 越大越明显，`text-N` 越大越次要。

### 2.1 表面阶梯

| token | 值 | 用在哪 |
| --- | --- | --- |
| `canvas` | `#0F0F14` | App 底色、滚动区底色 |
| `surface-1` | `#16161D` | 卡片、面板、列表容器 |
| `surface-2` | `#1D1D26` | 卡片内嵌区、表单区、hover 态 |
| `surface-3` | `#24242E` | header、下拉菜单、tooltip、行 hover |
| `surface-4` | `#2C2C38` | 弹窗头、选中行、输入框聚焦底色 |
| `terminal-bg` | `#0A0D12` | 终端与代码块底色 |

阶梯规则：**不许跳级**。画布上的容器用 `surface-1`，`surface-1` 里再套一层用 `surface-2`，浮层用 `surface-3`。

### 2.2 发丝边框（三档）与文字（四档）

| token | 值 | 用在哪 |
| --- | --- | --- |
| `hairline-1` | `#23232D` | 默认分隔线、卡片外框 |
| `hairline-2` | `#34343F` | 输入框边框、表格线、hover 后边框 |
| `hairline-3` | `#45454F` | 选中态边框、focus 前的加强边 |
| `text-1` | `#F2F3F7` | 标题、强调正文、当前值 |
| `text-2` | `#C3C6D1` | 正文 |
| `text-3` | `#8A8E9C` | 次要说明、标签、元信息 |
| `text-4` | `#5C6070` | 占位符、禁用文字、脚注 |

边框宽度统一 1px。只有「输入框聚焦」和「选中卡片」允许 2px，且必须配合颜色变化。

### 2.3 强调色（MuseLoop 蓝）

| token | 值 | 用在哪 |
| --- | --- | --- |
| `accent` | `#3659DD` | 主按钮底色、选中页签渐变起点、焦点环、链接 |
| `accent-hover` | `#4A6BE8` | 主按钮 hover |
| `accent-active` | `#2B46B0` | 主按钮按下 |
| `accent-focus` | `rgba(54, 89, 221, 0.50)` | 2px 焦点环 |
| `accent-subtle-bg` | `#171C3A` | 强调色弱底（信息条、选中行底） |
| `accent-subtle-border` | `#2F3C7A` | 强调色弱底的外框 |
| `accent-subtle-text` | `#93A8F5` | 弱底上的文字 |
| `on-accent` | `#FFFFFF` | 强调色底上的文字 |

强调色的用法只有四种：**品牌标识、主按钮、选中态、焦点环**。不允许拿强调色当卡片底色当装饰，不允许在同一屏出现第二个彩色强调。

### 2.4 语义色（状态）

每个状态给 bg / border / text / dot 四个值。bg 一律是深色弱底，dot 是最亮的那一档。

| 状态 | 含义 | bg | border | text | dot |
| --- | --- | --- | --- | --- | --- |
| `live` | 连着、在跑 | `#0F2620` | `#1E4B3C` | `#34D399` | `#34D399` |
| `processing` | 正在处理 | `#101E33` | `#1F3A5F` | `#60A5FA` | `#60A5FA` |
| `waiting` | 等人回答 | `#2A2110` | `#56451A` | `#FBBF24` | `#FBBF24` |
| `error` | 失败 | `#2C1418` | `#5C2830` | `#F87171` | `#F87171` |
| `completed` | 完成 | `#241C33` | `#4A3A6B` | `#C084FC` | `#C084FC` |
| `idle` | 空闲 | `#1B1B23` | `#3A3A46` | `#9CA3AF` | `#9CA3AF` |
| `unknown` | 未知 / 取不到 | `#17171E` | `#2A2A33` | `#6B7280` | `#6B7280` |
| `stopped` | 已停止 | `#1B1B23` | `#3A3A46` | `#A3A3A3` | `#A3A3A3` |

映射规则：

- CAO 的 `IDLE`（终端空闲、在等下一条输入）→ MuseLoop 的 `idle`。
- CAO 的 `PROCESSING` → `processing`，圆点带脉冲动画（1.2s 一次，opacity 1→0.35→1）。
- CAO 的 `WAITING_USER_ANSWER` → `waiting`，文案统一写「待输入」。
- CAO 的 `COMPLETED` → `completed`，用紫而不是绿，避免和 `live` 混淆。
- CAO 的 `ERROR` → `error`。
- CAO 的 `STOPPED` → `stopped`。
- 取不到状态 → `unknown`，文案写「未知」，不要写「-」。

### 2.5 危险与警告

| 用途 | 值 |
| --- | --- |
| 危险主按钮底 | `#C2413C` |
| 危险主按钮 hover | `#D9534E` |
| 危险文字 | `#F87171` |
| 警告文字 | `#FBBF24` |
| 警告底 | `#2A2110` |

---

## 3. 字体与字阶

### 3.1 字体族

| 用途 | 字体栈 |
| --- | --- |
| 正文与界面 | `SF Pro Text, -apple-system, system-ui, sans-serif` |
| 标题 | `SF Pro Display, -apple-system, system-ui, sans-serif` |
| 等宽 | `SF Mono, ui-monospace, Menlo, monospace` |

macOS 自带前两个，第三个系统自带。不内嵌字体文件。

### 3.2 字阶表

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
- 正文里不加粗；强调靠换成 `text-1` 或加粗 600 二选一，不叠加颜色强调和加粗。
- 单行省略用尾部 `…`，多行最多 3 行后省略（`-webkit-line-clamp: 3`）。

---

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

| token | 值 | 用在哪 |
| --- | --- | --- |
| `radius-chip` | 4px | 小色块、key=value 芯片 |
| `radius-tag` | 6px | 行内标签、路径标签 |
| `radius-button` | 8px | 按钮、输入框、下拉 |
| `radius-card` | 12px | 卡片 |
| `radius-panel` | 16px | 面板容器、弹窗 |
| `radius-pill` | 9999px | 状态胶囊、页签选中胶囊 |

规则：矩形内容用 `radius-button` 及以下；可点的大块容器用 `radius-card`；全屏或接近全屏的层用 `radius-panel`；只有「胶囊状语义对象」才用 `radius-pill`——主按钮不用胶囊。

---

## 5. 层级与深度

| 层级 | 表面 | 边框 | 投影 | 用在哪 |
| --- | --- | --- | --- | --- |
| L0 画布 | `canvas` `#0F0F14` | 无 | 无 | 页面底、滚动区 |
| L1 容器 | `surface-1` `#16161D` | `hairline-1` 1px | 无 | 卡片、面板、列表 |
| L2 内嵌 | `surface-2` `#1D1D26` | `hairline-1` 1px | 无 | 表单区、详情区、代码块 |
| L3 浮层 | `surface-3` `#24242E` | `hairline-2` 1px | `0 8px 24px rgba(0,0,0,0.45)` | header、下拉、tooltip |
| L4 模态 | `surface-3` `#24242E` | `hairline-2` 1px | `0 24px 64px rgba(0,0,0,0.55)` | 确认框、弹窗 |

投影只允许出现在 L3 与 L4，且必须同时有 1px 边框。其余一律不投影。

焦点环：`outline: 2px solid rgba(54, 89, 221, 0.50)`，`outline-offset: 2px`，圆角随元素圆角。焦点环画在元素外侧，不占布局空间。

滚动条：宽 6px，轨道透明，滑块 `#34343F`，圆角 3px，hover `#45454F`。滚动条只在这两种状态之间变化，不做渐隐动画。

---

## 6. 组件规格

### 6.1 App 外壳

```
┌──────────────────────────────────────────────┐
│ Header  56px                                 │  surface-3 + hairline-1 下边框
│ [logo 32] MuseLoop          3 sessions  Live │
├──────────────────────────────────────────────┤
│ Tab bar 44px                                 │  canvas + hairline-1 下边框
│ [Home][Profiles][Agents]...                  │
├──────────────────────────────────────────────┤
│ Content  max-width 1280, padding 24/24       │  canvas
└──────────────────────────────────────────────┘
```

**Header（高 56px）**

- 底色 `surface-3` `#24242E`，下边框 1px `hairline-1`。不用毛玻璃（桌面端没有滚动内容透出，省一层合成开销）。
- 左：logo 32×32（用 `brand/assets/icons/museloop-app-icon-1024.png` 缩放），与标题间距 12px；标题 `title-lg` 20px/600 `text-1`。
- 右：session 计数 `caption` 12px `text-3`（形如 `3 sessions`），与连接状态间距 16px。
- 连接状态：图标 14px + 文案 `caption` 12px。Live 用 `live` 的 dot 色 `#34D399`，Offline 用 `error` 的 `#F87171`；文案照写 `Live` / `Offline`，不只给图标。

**Tab bar（高 44px）**

- 容器：`canvas` 底 + 1px `hairline-1` 下边框；内边距 `8px 24px`；按钮之间间距 4px。
- 页签按钮：内边距 `8px 16px`，圆角 8px，字号 `body` 14px/500，图标 16px + 文字间距 8px。
- 未选中：`text-3` `#8A8E9C`，hover 时文字变 `text-1`、底色 `surface-2` 50% 透明。
- 选中：底色为 `accent` → `#4A6BE8` 的横向渐变（左到右），文字 `on-accent`，加 `0 4px 12px rgba(54,89,221,0.20)` 的强调色投影。这一处投影是全局唯一允许的「装饰性」投影，因为它同时带着背景色。
- 徽章：页签右侧计数胶囊，高 18px，内边距 `0 6px`，圆角 `radius-pill`，字号 11px。选中态用 `rgba(255,255,255,0.20)` 底，未选中用 `surface-3`。
- 快捷键：tooltip 显示 `Alt+1` … `Alt+9`，`Alt+0` 固定给最后一个页签。页签超过 10 个时，多出来的排到第二行，不隐藏。
- 导航锁：保存进行中时，除当前页签外全部置灰（`text-4` + 禁用手型），并给出 tooltip「先完成或取消当前保存」。

**内容容器**

- 最大宽度 1280px 居中（对应 CAO 的 `max-w-7xl`），左右内边距 24px，上下内边距 24px。
- 全屏页（终端分屏）例外：铺满视口，padding 16px/12px，不居中。

**Snackbar**

- 固定右下角，距右 16px、距下 16px；内边距 `12px 16px`；圆角 8px；1px 边框；L4 投影。
- 三种类型：`success` 底 `#14603C` / 边 `#1E7A4E` / 图标 `checkmark.circle.fill`；`error` 底 `#7A2727` / 边 `#A33A3A` / 图标 `xmark.circle.fill`；`info` 底 `#1B3A8C` / 边 `#2B4FB8` / 图标 `info.circle.fill`。
- 图标 18px，文字 `body` 14px `on-accent` 白，最多两行，3 秒后自动消失。

### 6.2 卡片

- 底色 `surface-1` `#16161D`，边框 1px `hairline-1`，圆角 `radius-card` 12px，内边距 16px。
- 卡片标题：`title` 16px/600 `text-1`，左侧可带 15px 图标（`text-3`）；标题行与内容间距 8px。
- 卡片右上角可放状态或版本号：`mono-sm` 12px `text-3`。
- hover：边框升到 `hairline-2`。可点击的卡片再加 `cursor: pointer`。
- 卡片之间间距 16px；网格布局 `gap: 16px`。

### 6.3 状态胶囊

结构固定为「圆点 + 文案」，任何状态都不能只显示圆点。

- 尺寸：高 20px，内边距 `0 8px`，圆角 `radius-pill`，圆点 8×8 居左，圆点与文字间距 6px。
- 底色用第 2.4 节的 bg，边框用同色 border（1px），文字用同色 text，字号 12px/500。
- `processing` 的圆点带脉冲动画（1.2s 循环，opacity 1 → 0.35 → 1）。其余状态不动画。
- 文案：Idle / Processing / Awaiting Input / Error / Completed / Stopped / Unknown，中文界面用「空闲 / 处理中 / 待输入 / 失败 / 已完成 / 已停止 / 未知」。
- 同一行里胶囊不超过 8 个，超出换行。

### 6.4 按钮

统一高度 32px（小号 28px，大号 36px），圆角 `radius-button` 8px，内边距 `0 12px`，字号 `button` 13px/500，图标 14px 与文字间距 6px。

| 类型 | 底色 | 文字 | 边框 | hover | active |
| --- | --- | --- | --- | --- | --- |
| 主 | `accent` `#3659DD` | `#FFFFFF` | 无 | `accent-hover` `#4A6BE8` | `accent-active` `#2B46B0` |
| 次 | `surface-2` `#1D1D26` | `text-1` | 1px `hairline-2` | `surface-3` `#24242E` | `surface-4` |
| 幽灵 | 透明 | `text-2` | 无 | `surface-2` | `surface-3` |
| 危险 | `#C2413C` | `#FFFFFF` | 无 | `#D9534E` | `#A83733` |
| 危险幽灵 | 透明 | `#F87171` | 1px `#5C2830` | `#2C1418` | `#3A1A1F` |

规则：

- 一屏之内主按钮只允许一个（表单提交除外）。次要动作一律用次按钮或幽灵按钮。
- 禁用态：整体 `opacity: 0.40`，且不可点击（不能用只改颜色糊弄）。
- 所有按钮都有 `:focus-visible` 焦点环。
- 破坏性动作不用主按钮配色，用「危险」或「危险幽灵」，且按钮文案要写成动词短语（「删除 session」「关闭 daemon」），不写「确定」。

### 6.5 列表行

- 行高 40px（双行 52px），横向内边距 12px，纵向 8px；行之间 1px `hairline-1` 分隔线（容器级，不给每行画框）。
- 主文案 `body` 14px `text-1`；次要文案 `caption` 12px `text-3`；ID/路径用 `mono-sm` 12px `text-3`。
- hover：底色 `surface-2`，无位移。
- 选中：底色 `accent-subtle-bg` `#171C3A`，左边框 2px `accent`，右侧元素保持原样。
- 行尾操作按钮：默认隐藏（`opacity: 0`），行 hover 或该行被选中时显示（`opacity: 1`），避免列表出现一排按钮。
- 列表容器：`surface-1` + 1px `hairline-1` + 圆角 12px，超出部分内部滚动。

### 6.6 表单控件

| 控件 | 高度 | 内边距 | 底色 | 边框 | 圆角 | 字号 |
| --- | --- | --- | --- | --- | --- | --- |
| 单行输入 | 32px | `0 12px` | `surface-2` | 1px `hairline-2` | 8px | 13px |
| 多行文本域 | 最小 96px | `8px 12px` | `surface-2` | 1px `hairline-2` | 8px | 13px |
| 下拉选择 | 32px | `0 32px 0 12px` | `surface-2` | 1px `hairline-2` | 8px | 13px |
| 开关 | 36×20 | — | 关 `#3A3A46` / 开 `accent` | 无 | `radius-pill` | — |
| 复选框 | 16×16 | — | 未选透明 / 选中 `accent` | 1px `hairline-2` | 4px | — |
| 滑块 | 轨道 4px | — | 轨道 `hairline-2` / 填充 `accent` | — | `radius-pill` | — |

- 占位符文字 `text-4` `#5C6070`。
- 聚焦：边框换成 `accent`（1px，不加粗）+ 2px 焦点环。
- 报错：边框 `#A33A3A`，下方 4px 处一行 `caption` 12px `#F87171` 的错误说明，不只把边框变红。
- 字段标签在控件上方，`caption` 12px `text-3`，与控件间距 6px。
- 表单分区之间间距 24px，分区之间用 1px `hairline-1` 分隔。

### 6.7 空态 / 错误态 / 载入态

**空态**：垂直居中，图标 32px `text-4`，主文案 `title` 16px `text-2`，副文案 `body-sm` 13px `text-3`（最多两行），可选一个主按钮。上下留白 48px。列表为空时用 24px 留白，不用 48px。

**错误态**：容器底 `error` 的 bg `#2C1418`，边框 `#5C2830`，圆角 8px，内边距 12px；图标 `exclamationmark.triangle.fill` 16px `#F87171`；标题 `body` 14px/600 `#F87171`；正文 `caption` 12px `text-2`；右上一个「重试」次按钮。HTTP 错误要显示状态码。

**载入态**：优先用骨架屏——`surface-2` 的块 + 1.5s 的 opacity 0.5→1 呼吸动画，形状与真实内容一致。短于 200ms 的操作不显示载入态。按钮内联载入用 14px 的 `arrow.triangle.2.circlepath` 旋转图标，文案换成进行时（「正在删除…」）。

### 6.8 对话框与确认框

- 遮罩：`rgba(0,0,0,0.60)`，覆盖全窗。
- 容器：`surface-3` `#24242E`，1px `hairline-2`，圆角 `radius-panel` 16px，L4 投影；宽 480px（确认框）/ 800px（输出查看器）/ 最大 90% 视口高。
- 头部：内边距 `24px 24px 16px`；40×40 圆角 12px 的图标底（危险用 `#2C1418` + `#F87171`，警告用 `#2A2110` + `#FBBF24`）；标题 `title-lg` 20px/600 `text-1`；说明 `body-sm` 13px `text-2`；右上角关闭按钮 16px 图标、`text-3`→hover `text-1`。
- 详情表：内嵌 `surface-2` 容器，内边距 12px，每行「标签 `caption` `text-3` / 值 `mono-sm` `text-2`」，两列对齐。
- 打字确认：危险操作可要求键入目标名，输入框 `mono`，确认按钮在输入不匹配时 `opacity 0.40` 禁用。
- 底部动作区：`surface-2` 底 + 顶部 1px `hairline-1`，内边距 `16px 24px`，按钮右对齐、间距 12px。默认焦点落在「取消」。
- `Esc` 关闭；点击遮罩关闭；危险操作的确认框点遮罩**也**关闭（确认框是一次性动作，不需要二次确认）。

### 6.9 终端面板

- 底色 `terminal-bg` `#0A0D12`（比画布更深，模拟终端感），边框 1px `hairline-1`。
- 头部高 40px：`surface-3` 底 + 下边框；左侧终端图标 16px `accent`、terminal id 用 `mono-sm` 12px `text-2`、provider 标签 `caption` 12px `text-3` 配 `surface-4` 底 + 4px 圆角；右侧关闭按钮。
- 终端正文字号 13px，行高 1.2，等宽字体。
- 分屏时每个面板之间 8px 间隙，各自圆角 8px。
- 终端区不放浮动按钮，所有操作（输入、发送）在面板头部或底部固定条。

### 6.10 徽章与计数

- 计数徽章（页签上、卡片右上）：高 18px，内边距 `0 6px`，`caption` 12px/500，圆角 `radius-pill`。
- 状态徽章（已完成/失败等）按第 6.3 节走状态胶囊。
- 计数徽章超过 99 显示 `99+`。
- 徽章底色只用三档：`surface-3`（中性）、`surface-4`（强调/高对比）、语义色的 bg（状态）。不用渐变。

### 6.11 Tooltip

- 延迟 400ms 出现，悬停移开 100ms 消失。
- 底色 `surface-3`，1px `hairline-2`，圆角 8px，内边距 `6px 8px`，`caption` 12px `text-1`，L3 投影。
- 最大宽 240px，超出换行。快捷键提示写成 `Alt+3`（反引号或等宽字体）。
- 禁用态元素也要能出 tooltip（用外层包裹）。

---

## 7. 页签布局骨架

MuseLoop 有 13 个页签。下面逐个写清骨架，参照 CAO 对应面板的密度。

### 7.1 会话（Home）

参照 CAO `DashboardHome`。自上而下：

1. **状态汇总条**：`surface-1` 卡片，内边距 16px，一行横排每个状态「8px 圆点 + 计数 + 状态名」，间距 12px；`processing` 的圆点带脉冲。
2. **筛选条**：一行，`surface-1` 卡片 + 1px `hairline-1`，内边距 12px。内含 agent 类型下拉、状态下拉、排序切换（图标按钮，带 `ArrowDownUp` 语义，切换后 `title` 文案更新为「按最近活动排序」）。
3. **会话卡片列表**：每个 session 一张 `surface-1` 卡片。卡片头一行：session 名 `title` 16px/600 `text-1`（等宽）+ 右侧状态胶囊；卡片体是 terminal 行（见 6.5），每行左侧 agent 名 14px、右侧相对时间 `caption` 12px `text-3`（格式照 CAO：`just now` / `5m ago` / `2h 30m ago` / `3d 4h ago`）。
4. **展开的 terminal 详情**：卡片内下沉一块 `surface-2`，含 terminal 列表与「打开终端」「查看输出」「待输入」三个动作按钮。
5. **底部小卡片行**：健康卡（Server）与 Fleet 卡并排，各占一半宽，各自带一个 15px 图标 + 标题 + 版本号（`mono-sm`）。

### 7.2 Profiles

参照 CAO `ProfilesPanel`。左列表 + 右详情的两栏布局：

- 栏宽比 `minmax(260px, 1fr) : 2fr`，间距 16px。
- 左栏：`surface-1` 卡片，顶部搜索框（左侧 9px 处一个 16px 放大镜图标，文字左内边距 36px），下面是可滚动列表，每项 40px 行。
- 右栏：`surface-1` 卡片，标题 `title-lg`，下面是 profile 名（等宽 `title`）、职责说明、能力标签（`radius-tag` 6px 圆角，`surface-3` 底 + `caption` 12px）。
- 顶部操作区：左「从模板安装」（次按钮）、右「新建 profile」（主按钮）。

### 7.3 Agents（派活）

参照 CAO `AgentPanel`。上下两块 `surface-1` 卡片：

1. **选 agent**：卡片头是 `SESSIONS (3)` 这类大写标签（`micro` 11px/500 `text-3` + 字距 0.2px）+ 右侧一个 48px 宽的 provider 下拉。列表项是可点选的 40px 行，选中行用 `accent-subtle-bg` + 2px 左强调边。
2. **派活表单**：profile 下拉（宽 192px）、任务文本域、工作目录输入（等宽字体）、参数区（每项一个 `surface-2` 小卡）。
3. **动作按钮**：主按钮「派活」在表单底部右侧；旁边「优雅退出」「关闭终端」用次按钮；删除用危险幽灵按钮。提交中主按钮变灰并显示旋转图标。

### 7.4 Flows

参照 CAO `FlowsPanel`。上方一行：新建 flow 的主按钮（占满左栏宽度）。下方左右两栏 `20rem : minmax(0, 1fr)`，间距 24px：

- 左栏：flow 列表卡（`surface-1`），每项两行——flow 名 `body` 14px + cron 表达式 `mono-sm` 12px `text-3`；右侧一个开关（开=accent）。
- 右栏：flow 详情卡，含描述、启用状态、来源、删除按钮（危险幽灵）。

### 7.5 Settings

参照 CAO `SettingsPanel`。单列卡片，最大宽 720px。

- 每个设置项一行：左「名称 `body` 14px `text-1` + 说明 `caption` 12px `text-3`」两行文本，右侧控件（输入框 260px 宽 / 开关）。
- 分区之间 1px `hairline-1` 分隔线，分区间距 24px。
- 顶部一个「保存」主按钮，保存后右下角 snackbar 提示。没有改动时按钮禁用。

### 7.6 Memory

参照 CAO `MemoryPanel`。顶部一行：视图模式切换（`surface-2` 底 + 1px `hairline-2` 的分段控件，整组圆角 8px，当前项底 `surface-4`）、搜索框（宽 288px，等宽字体）。下面：

- 列表视图：`surface-1` 卡片，每条记忆一行（左侧内容 `body` 14px，右侧来源与时间 `caption`）。
- 图谱视图：全屏 `terminal-bg` 底，节点用 8px 圆点 + `surface-4` 底标签，边 `hairline-2`。
- 导出按钮放在卡片右上角（次按钮 + 向下箭头图标）。

### 7.7 Workflows

参照 CAO `WorkflowsPanel`。左列表 + 右详情，栏宽 `20rem : minmax(0, 1fr)`，间距 24px。

- 左栏：新建 workflow 的主按钮 + 运行列表（`surface-1` 卡，每项两行：workflow 名 `body` 14px + 相对时间 `caption`）。
- 右栏：
  - **运行详情**：高 40px 头（workflow 名 `title` 17px/600 `text-1` + 右侧状态胶囊），下面分三块——参数区（键值对，等宽）、事件流（垂直时间线，每步 32px 一行，左侧 8px 状态点 + 连线 1px `hairline-1`）、产物区（文件列表，每行 `mono-sm` + 大小 + 下载按钮）。
  - **事件流**：左列步骤名与状态点，右列时间戳 `mono-sm`，失败的步骤行展开显示 stderr（`terminal-bg` 代码块）。
  - **回放**：底部一条控制条——播放/暂停按钮、进度条（`accent` 填充）、速度选择（1× / 2× / 4×）。回放中的事件行用 `accent-subtle-bg` 高亮。

### 7.8 Plugins

参照 CAO `PluginsPanel`。顶部一个搜索 + 来源过滤；下面每插件一张 `surface-1` 卡片：

- 头一行：插件名 `title` 16px/600（等宽）+ 来源标签 `radius-tag` + 右侧校验结果胶囊（通过=completed，失败=error）。
- 体：能力描述 `body-sm`、版本 `mono-sm` `text-3`、入口点列表（每行 `mono-sm`）。
- 底部操作：删除用危险幽灵按钮，删除走第 6.8 节的确认框。

### 7.9 Workspace（分屏）

参照 CAO `WorkspacePanel`。**不走 1280px 居中列**，铺满视口：

- 左栏宽 256px，`surface-1` 底 + 右侧 1px `hairline-1`，内含 `SESSIONS (n)` 大写标签与会话列表。
- 右侧主区是分屏网格，列数 1–3 可切，格间 8px；每格是第 6.9 节的终端面板；空格子显示居中的加号虚线框（`hairline-2` 1px 虚线、圆角 8px、`text-4` 文字「打开终端」）。
- 顶部一条 40px 工具条：左是布局切换图标（1 列 / 2 列 / 3 列），右是「关闭面板」。

### 7.10 MuseLoop 额外页

**系统页（System）** — 九个子区用顶部一行分段选择器切换：命令 / 信息 / 健康 / 运维 / fleet / shell / 环境变量 / 配置 / 启动决定。

- 运维区的每个危险动作一个 `surface-1` 卡片：标题 `title` 16px、说明 `caption`、右侧一个危险按钮；执行结果贴在卡片下方 `terminal-bg` 代码块里，`mono-sm` 12px，带退出码。
- 只读命令区：命令列表每行 `mono-sm` 等宽命令 + 右侧「复制」幽灵图标按钮。
- 失败时**退出码与 stderr 原文都要摆出来**，不吞掉（这是 #51 静默失败专项的口径）。

**机器（Machines）** — 表格形态：列宽分别为 名称（1fr）/ 状态（96px）/ 地址（200px）/ 最近活动（120px）/ 操作（120px）。行高 44px。名称用等宽字体。操作列两个图标按钮（连接、重命名），删除走确认框。

**模板（Templates）** — 卡片网格，3 列（窗口宽 < 1100px 时 2 列，< 760px 时 1 列），格间 16px。每张卡：图标 32px + 名称 `title` 16px + 描述 `body-sm` 两行 + 底部「安装」次按钮。

**执行与文件（Toolbox）** — 左右分栏 320px : 1fr。

- 左栏是文件树：目录与文件用 14px，目录用 `chevron.right` 前缀（展开时转 `chevron.down`），行高 28px，选中行 `accent-subtle-bg`。
- 右栏上半是命令输入区（多行文本域 + 「运行」主按钮），下半是输出区 `terminal-bg` 代码块，等宽 13px。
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

1. 画布固定 `#0F0F14`，层级只靠 `surface-1`→`surface-4` 四档阶梯 + 1px 发丝线表达。
2. 强调色 `#3659DD` 只用于品牌标识、主按钮、选中态、焦点环这四处。
3. 每个状态胶囊都带文案，不允许只有颜色。
4. 行高压到 40px、卡片内边距压到 16px，一屏多放信息而不是多放留白。
5. 破坏性动作走确认框，确认框写清删的是什么、后果是什么，必要时要求打字确认。
6. 所有交互元素都支持键盘操作，焦点环 2px `rgba(54,89,221,0.50)` 偏移 2px。
7. 数字、ID、路径、命令、耗时统一等宽字体（SF Mono 12–13px）。
8. 表格与列表用容器级分隔线，不给每一行单独画框。
9. 错误信息必须带 HTTP 状态码、退出码或 stderr 原文，不做「操作失败」了事。
10. 空态给图标 + 一句话 + 可选的一个动作按钮，不堆三行说明。
11. 骨架屏的形状与真实内容一致，避免加载完布局跳一下。
12. 同一屏只允许一个主按钮，其余动作降级为次按钮或幽灵按钮。

**Don't**

1. 不做浅色模式。深色是默认，也是唯一。
2. 不在深色界面用投影做层级（除弹窗、下拉、snackbar、选中页签这四处）。
3. 不跳表面阶梯（画布上直接放 `surface-3`）。
4. 不用强调色当卡片底色或大面积背景。
5. 不用胶囊形主按钮，不用纯黑 `#000000` 当画布。
6. 不在列表里常驻一排操作按钮，操作按钮在 hover / 选中时才出现。
7. 不同时上两个彩色强调（蓝 + 绿同时当主色）。
8. 不用纯文字猜状态颜色，必须圆点 + 文案两件套。
9. 不隐藏错误信息，不把失败折叠成一句「出错了」。
10. 不在按钮里塞超过 4 个字的中文（「立即同步配置」→「同步」）。
11. 不为装饰加渐变（除选中页签的强调色渐变）。
12. 不在 loading 时清空已有数据，刷新要保留旧内容直到新内容到位。

---

## 10. 验收清单

判断「像了」的唯一标准：与 CAO Web UI 2.5.5 的对应屏**并排截图逐屏对照**。步骤见 `docs/reference/screenshot-comparison.md`。

### 10.1 全局（每屏都查）

- [ ] 画布是 `#0F0F14`，页面底色与 CAO 一致。
- [ ] Header 高 56px，logo 32px，右侧 session 数与 Live/Offline 都带文字。
- [ ] 页签选中态是蓝→亮蓝的横向渐变胶囊，未选中是灰色文字。
- [ ] 内容区最大宽 1280px 居中，左右内边距 24px。
- [ ] 焦点环是 2px 蓝色半透明环，偏移 2px。
- [ ] 滚动条 6px，滑块深灰。
- [ ] 正文是 SF Pro，ID 与命令是 SF Mono。
- [ ] 没有浅色残留，没有投影滥用的卡片。

### 10.2 逐屏对照点

| 屏 | 对照 CAO | 必须一致的点 |
| --- | --- | --- |
| 会话 | `DashboardHome` | 状态汇总条的数字与顺序、筛选条的三件套、相对时间格式（`just now` / `5m ago` / `2h 30m ago` / `3d 4h ago`）、底部 Server + Fleet 两张卡 |
| Profiles | `ProfilesPanel` | 左列表右详情的 1:2 栏宽、搜索框左侧图标、模板安装与新建两个按钮的位置 |
| Agents | `AgentPanel` | 上选下派的两块结构、provider 下拉宽度、动作按钮的按钮配色层级 |
| Flows | `FlowsPanel` | 左列表右详情的 20rem 分栏、开关位置、cron 表达式用等宽字体 |
| Settings | `SettingsPanel` | 名称 + 说明在左、控件在右、每行 44px 高的节奏 |
| Memory | `MemoryPanel` | 视图切换分段控件、搜索框宽度、图谱视图的深底 |
| Workflows | `WorkflowsPanel` | 左列表右详情的 20rem 分栏、事件流时间线的点位与连线、运行详情头部的状态胶囊位置 |
| Plugins | `PluginsPanel` | 卡片头的名称 + 来源标签 + 校验结果胶囊三件套位置 |
| 分屏 | `WorkspacePanel` | 左栏 256px、格间 8px、面板头部 40px、终端底色比画布更深 |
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

### 10.4 量化门槛

以下为硬指标，不达标即视为未完成：

| 项 | 门槛 |
| --- | --- |
| 主色 | 界面里出现的蓝色只有 `#3659DD` 及其 5 个衍生值 |
| 表面档数 | 恰好 4 档 + 1 个终端底色 |
| 字号种类 | 不超过 10 种（本文第 3.2 节列全） |
| 圆角种类 | 不超过 6 种（第 4.2 节列全） |
| 阴影 | 只出现在弹窗、下拉、tooltip、snackbar、选中页签 |
| 行高 | 列表行 40px / 双行 52px / 设置项 44px / 终端头 40px |
| 焦点环 | 所有可交互元素 Tab 走一遍，焦点环全部可见 |

---

## 11. 与 CAO 的差异与理由

| 项 | CAO 2.5.5 | MuseLoop | 理由 |
| --- | --- | --- | --- |
| 主色 | emerald `#059669` / `#10b981` | MuseLoop 蓝 `#3659DD` | 品牌要求；换成蓝后 emerald 只保留给 `live` 状态语义 |
| 状态色 | `cao-success` `#34d399` / `cao-info` `#60a5fa` / `cao-accent` `#c084fc` / `cao-warning` `#fbbf24` / `cao-danger` `#f87171` | 同值，沿用 | 这些是 CAO 已有的成熟语义色，色相不冲突，直接复用最省事 |
| 画布 | `#0f0f14` | `#0f0f14` | 与 CAO 完全一致，截图对照才有意义 |
| 表面阶梯 | Tailwind gray-900/800/700 承担多档 | 显式四档 `surface-1..4` | Tailwind 的 gray 阶梯在深底上区分度不够；显式写死才好验收 |
| 焦点环 | `outline: 2px solid #059669` | `2px solid rgba(54,89,221,0.50)` | 焦点环用主色，符合主流做法；主色随品牌改 |
| 页签 | 渐变胶囊 + 阴影 | 同样保留 | CAO 的选中态识别度够，直接照抄结构 |
| 主题切换 | 无 | 无 | 深色单主题，不做浅色 |
| 字体 | 系统 sans | SF Pro + SF Mono | macOS 原生，无需内嵌 |

---

## 12. 实施约束

- 本文件只定义视觉与交互，**不含**数据模型、接口、状态机；那些在各自的 spec 里。
- 所有数值最终要落到 `app/Sources/MuseLoopKit/` 的一个主题常量表里，视图只读常量，不在视图里写死颜色值。
- 新增颜色、新增字号、新增圆角都要先改本文件，再改代码——本文件是 token 的唯一出处。
- 本文件里没写到的界面细节，实现时可以自由发挥；一旦定下来并被两处以上使用，就要补回本文件。

---

## 附：参考来源

| 来源 | 用途 |
| --- | --- |
| CAO Web UI 2.5.5 `web/src/App.tsx`、`index.css`、`tailwind.preset.cjs`、`components/StatusBadge.tsx`、`status.generated.ts`、`components/DashboardHome.tsx` 及各面板 | 结构骨架、密度、交互节奏、状态分类 |
| `design-refs/linear.app-DESIGN.md` | 四档表面阶梯、发丝边框三档、焦点环规则、圆角刻度 |
| `design-refs/cursor-DESIGN.md` | 字阶命名法、按钮内边距 8/14、代码区等宽字体规则 |
| `design-refs/anthropic-DESIGN.md`、`claude-DESIGN.md` | 标签/字段的字阶与字距、控件圆角 8px |
| `design-refs/github-DESIGN.md` | 表格与列表的密度、发丝线分隔的行 |
| `design-refs/vercel-DESIGN.md` | 按钮尺寸体系（14/16/24px 行高）、无投影分层 |
| `brand/assets/mascot-tokens.json` | 品牌色 `#3659DD`、品牌资产清单 |

参考文件里的具体配色一律不采用，只取规则。
