# 桌面 App 用原生 SwiftUI，后端用 CAO + herdr-core

MuseLoop 桌面 App 从零写：界面是原生 SwiftUI，后端是 CAO（编排）和 herdr-core（终端保活与原生状态），不用 Electron，也不用 WKWebView 承载 web 界面。沿用产品决定：不做 Web 版、不做自动更新、不做云端与手机连接、最低 macOS 13.4、用 SwiftPM 不开 Xcode 工程。

## Considered Options

- Electron + React：MuseLoop-old 走过的路，实测装好的 app 总 RSS 445MB，其中 renderer 365MB、Go daemon 14MB。弃用。
- Swift 壳 + WKWebView 承载 React：MuseLoop-old 现在的做法。弃用，因为这次要的是原生界面。
- 复用 MuseLoop-old 的 Swift 壳层（进程守护、托盘、菜单、通知、深链、构建脚本）。弃用，全部从零写。
- 在 Herdr app 里写 mods 接 CAO。弃用：mods 不能用 HTML 和 web view，复杂面板表达力不够。
- fork herdr-app（Rust + GPUI）加 CAO 面板。弃用：要进 Rust 代码库。
- 后端用 Go daemon + tmux（MuseLoop-old 的做法）。弃用：换成 CAO + herdr-core。

## Consequences

- 界面工作量按 CAO Web UI 2.5.5 的 57 个 .tsx 界面文件全量重写；终端渲染用 SwiftTerm，终端画面走 CAO 的终端 WebSocket。
- `cao-server` 与 herdr-core 由 LaunchAgent 常驻，App 只探活和拉起；关窗口不杀 **worker**。
- 第一版 ad-hoc 签名、本机自用；没有 Apple 开发者账号，不做公证。
