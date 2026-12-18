# 依赖盘点

盘点时间：2026-12-18。范围：MuseLoop 桌面 App 与它自带的后端运行时。

## App 自身

| 依赖 | 类别 | 用途 | 结论 |
| --- | --- | --- | --- |
| SwiftUI / AppKit / WebKit | 系统框架 | 外壳、窗口、WebView | 采用 |
| Foundation（URLSession、Process、FileHandle） | 系统框架 | 拉起自带后端、探活、读日志 | 采用 |
| MuseLoopKit（本仓） | 自有 | 品牌色、素材读取、应用元信息、崩溃兜底与日志 | 采用 |

App 不再引第三方 Swift 包（SwiftTerm 已随原生终端方案一起移除）。

## 自带后端运行时（打进 `Contents/Resources/`）

| 组件 | 来源 | 体积 | 许可证 |
| --- | --- | --- | --- |
| CPython 3.14（可重定位） | uv 托管的 python-build-standalone | 含在下面 | PSF |
| `cli-agent-orchestrator` 及其依赖 | 上游发布包（PyPI，版本见 `Licenses/CAO-requirements.txt`） | 约 277 MB | Apache-2.0（`Licenses/CAO-LICENSE`、`CAO-NOTICE`） |
| `Herdr Core.app` | 本机安装位置（`hc` 的真实路径反推） | 6.6 MB | Apache-2.0（取自 Herdr.app 的 `LICENSE` 与 `THIRD-PARTY-NOTICES`；**公开发布前要向作者确认**） |

打包时逐个 `dist-info` 收集第三方 Python 依赖的许可证到 `Contents/Resources/Licenses/python/`。

## 用户必须自己准备的东西

一个 AI 命令行（codex / claude / kiro 等）。它绑的是用户自己的账号与授权，App 不能替他装；
App 在需要跑 agent 的那一刻给安装引导，不在启动时静默检测。
