# 自带后端运行时 + WKWebView 承载 CAO 界面 + 只在表层做品牌化

日期：2026-12-18。取代 0001、0002、0004、0005（那四份描述的是「原生重写 CAO 界面」的旧方向）。

## 决定

1. **后端运行时随 App 打包**。`Contents/Resources/` 里带一份可重定位的 CPython + 上游发布包 `cli-agent-orchestrator`（含它的 Web 界面）+ `Herdr Core.app`，加一组启动器（`cao-server` / `cao` / `cao-mcp-server` / `cao-ops-mcp-server` / `hc` / `herdr-core`）与许可证。
2. **只用自带的这一份**。不探测、不复用、不回落用户机器上已装的 CAO / herdr-core，也不用 PATH 上的安装位置。端口由 App 自己挑空闲的；数据落在 App 自己的 `~/Library/Application Support/MuseLoop/`（`CAO_HOME_DIR` 与 herdr 的 `XDG_*` 全部指过去）。
3. **界面 = 原生外壳 + WKWebView**。原生只负责左侧导航、品牌区、语言切换、启动/失败态；CAO 的全部页面与功能由自带后端提供，App 不重写它们。
4. **品牌化与本地化只做表层**。用 `WKUserScript` 注入：藏掉上游顶栏页签、标题与页头换成 MuseLoop、浅色主题层、中文字典层。上游代码一个字节都不改 —— 上游会持续更新，运行时每次打包都从上游发布包重装一份原样的。
5. **用户唯一要自己准备的是 AI 命令行**（codex / claude / kiro 等，绑他自己的账号）。App 在需要时给引导，不在启动时静默检测。

## 依据

- 用户判据：把本机的 herdr 与 CAO 全部删掉，打开 App 依然完整可用。
- 实测（`scripts/verify-bundled-runtime.sh`）：干净环境（PATH 只有系统目录、HOME/CAO_HOME_DIR/XDG_* 全临时）下，自带 `cao-server --terminal herdr-app` 起得来，`GET /health` 200（`terminal_backend: herdr-app`）、`GET /` 200 text/html；CAO 自己用自带 `hc` 拉起隔离 core；用户原有的 9889 与 herdr-core 进程号前后一致。
- `--terminal herdr` 走的是 Herdr **App** 的 `herdr` 命令，干净机器上没有，启动即失败；`herdr-app` 走 herdr-core 的 RPC，才是自带运行时能用的那条路。

## 后果

- App 体积约 +280 MB（Python 运行时与依赖 277 MB + herdr-core 6.6 MB）。
- 打包机需要联网：默认从上游发布包装一份干净的 CAO（`MUSELOOP_BUNDLE_SOURCE=clean`），不再拷本机那份（它可能被改过）。
- 目前只带 arm64 运行时；Intel Mac 要另出一份。
- 第一版仍是 ad-hoc 签名；对外分发需要 Developer ID + 公证（票 #82）。
- herdr-core 的安装包里没有许可证文件；打包时取 Herdr.app 里的 Apache-2.0 与第三方声明，公开发布前要向作者确认。
