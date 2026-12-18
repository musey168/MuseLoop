# MuseLoop 设计规范

这份文档只管**人类看得见的那一层**：App 外壳与注入到 CAO 界面上的覆盖层。
CAO 的页面结构与交互由上游提供，我们不重写、不改源码。

## 1. 结构

| 层 | 谁负责 | 说明 |
| --- | --- | --- |
| 左侧导航 | 原生（`CaoWebShell`） | CAO 的页签，改到左边；标签从 Web 里的真实页签读，保证 1:1 |
| 品牌区 | 原生 | 侧栏顶部：吉祥物 + `MuseLoop`；底部：语言切换、版本、`© 2026 MuseLoop` |
| 页面内容 | 自带后端的 CAO Web 界面 | `WKWebView` 承载，不复刻、不改上游文件 |
| 启动态 / 失败态 | 原生 | 启动中给一句人话 + 转圈；失败给原因、日志尾巴、日志路径与「重试」，不让用户去终端敲命令 |

## 2. 覆盖层（注入，不改上游）

全部通过 `WKUserScript` 注入，脚本与样式随 App 资源打包（`app/Sources/MuseLoopKit/Resources/WebOverlay/`）：

| 覆盖层 | 作用 | 什么时候装 |
| --- | --- | --- |
| 藏顶栏页签 | `nav[role="tablist"]` 隐藏，导航交给原生侧栏 | 总是 |
| 品牌层 | 页面标题与页头里的上游产品名换成 `MuseLoop` | 总是 |
| 亮色主题层 | `museloop-light.css`：只覆盖颜色，不动结构与行为 | 系统浅色时 |
| 中文字典层 | `museloop-i18n.js`：字典 + DOM 观察器 | 语言选中文时 |

深色用 CAO 自己的深色；英文用 CAO 原生英文。语言只有 `zh-Hans` 与 `en-US`，默认跟随系统。

## 3. 硬约束

1. **不改上游**。上游（CAO、herdr-core）会持续更新，覆盖层只允许「注入」，不允许「补丁」。
2. **只有一套 token**。原生外壳的颜色走系统语义色与品牌色（`BrandPalette`，值来自 `brand/assets/mascot-tokens.json`），注入的 CSS 只覆盖颜色变量。
3. **每个状态都要有设计**：启动中、失败、空数据、加载中都不是默认样式糊过去。
4. **不用 emoji 当图标**；图标用 SF Symbols。
5. **不做装饰性动效**。

## 4. 品牌素材

唯一事实来源是 `brand/`（图标、logo、吉祥物、托盘图标）。`scripts/sync-brand-assets.sh` 把运行时需要的副本同步进 `app/Sources/MuseLoopKit/Resources/`。
