# MuseLoop

一个 macOS 桌面 App：把 CAO（多智能体编排）的全部页面与功能、以及 herdr-core（终端保活）的全部能力装进一个双击就能用的产品里。

**C 端产品**：后端运行时随 App 打包。别人下载安装后不需要装 Python、uv、tmux、CAO 或 herdr-core，App 自己把后端拉起来、自己管端口与数据目录、退出时自己收干净。

## 运行前提

- macOS 13.4 及以上（目前只带 Apple Silicon 运行时）
- 一个 AI 命令行（codex / claude / kiro 等）—— 它绑的是用户自己的账号与授权，App 不能替他装；需要跑 agent 时 App 会给引导
- 不需要：已安装的 CAO、herdr-core、tmux、uv、Homebrew

## 结构

| 路径 | 内容 |
| --- | --- |
| `app/Sources/MuseLoop/` | App：原生外壳（左侧导航 + 品牌区）、WKWebView 宿主、自带后端的启动与生命周期 |
| `app/Sources/MuseLoopKit/` | 品牌色与素材读取、应用元信息、崩溃兜底与日志、界面覆盖层资源（主题层 / 中文字典层） |
| `brand/` | 品牌素材包：图标、logo、吉祥物、托盘图标（唯一事实来源） |
| `scripts/` | 打包、自带运行时、验收脚本 |
| `docs/adr/` | 架构决策记录（当前方向见 0006） |
| `docs/DESIGN.md` | 人类可见层的规范：外壳、覆盖层、品牌 |
| `docs/dependencies.md` | 依赖与许可证盘点 |
| `GLOSSARY.md` | 术语表 |

## 命令

| 命令 | 作用 |
| --- | --- |
| `scripts/package-app.sh` | 打包 `.build/package/MuseLoop.app`：构建 + 自带后端运行时 + 图标 + 签名 + 校验 |
| `scripts/bundle-runtime.sh [APP]` | 只重打自带运行时（默认从上游发布包装一份干净的 CAO） |
| `scripts/verify-app.sh [APP]` | 校验打包产物：plist、图标、签名、自带运行时、启动器里没有写死的机器路径 |
| `scripts/verify-bundled-runtime.sh [APP]` | 隔离验收：PATH 只有系统目录、临时 HOME 与数据目录，只用自带运行时把后端拉起来，并断言用户原有的 9889 与 herdr-core 没被动过 |
| `scripts/sync-brand-assets.sh` | 把品牌素材同步进 App 资源 |
| `scripts/make-dmg.sh` | 打 DMG |

无界面验收入口（打包产物里）：

```bash
MuseLoop.app/Contents/MacOS/MuseLoop --runtime-selfcheck
```

它真拉起自带后端、探活、打印 JSON（`status: ready` + `baseURL` + `healthOK`），退出码 0 = 起来了。

## 自己带的运行时里有什么

- 可重定位的 CPython 3.14 + 上游发布包 `cli-agent-orchestrator`（含它的 Web 界面）
- `Herdr Core.app`（终端后端，CAO 用 `herdr-app` 后端经 RPC 驱动它）
- 启动器：`cao-server`（带看门狗：App 没了就把自己和 core 一起收掉）、`cao`、`cao-mcp-server`、`cao-ops-mcp-server`、`hc`、`herdr-core`
- 许可证：`Contents/Resources/Licenses/`

## 许可

本仓库 Apache-2.0。随包带的上游组件各自保留许可证，见 `docs/dependencies.md`。
