# 第三方库盘点与最土替代评估（票 #7）

盘点时间：2026-12-17。盘点范围：MuseLoop 桌面 App（app/ 包）第一版需要的全部依赖，
含已经用上的、打算用的、可以拿标准库顶替的，以及明确不引的。

约定：
- 「类别」= 第三方库 / 系统框架 / 语言标准库 / 资产（字体、素材）；
- 「依据」= 结论的证据文件，写清可复核的出处；
- 终端渲染库有实测报告，见 [docs/measurements/terminal-render-fidelity.md](measurements/terminal-render-fidelity.md)；
- 选型决策见 [docs/adr/0004-third-party-deps-and-terminal-rendering.md](adr/0004-third-party-deps-and-terminal-rendering.md)。

## 清单

| 依赖 | 类别 | 用途 | 是否必须 | 标准库能否重写 | 最土替代 | 代价 | 结论 | 依据 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| SwiftTerm | 第三方库 | 把 CAO 推的 PTY 原始字节画成终端画面：光标定位、擦行、滚动区、备用屏、256 色 | 必须 | 不能。系统没有 VT 模拟器，自研要自己实现终端状态机 | 自研最小 VT 解析器 + 网格渲染 | 实测：真实 TUI 流的行覆盖只有 50%–61%，视觉布局还原不了；要补齐光标/擦除/滚动区/备用屏，自研约 800–1500 行且要长期追 xterm 差异 | 保留 SwiftTerm，票 #12 引入 App 依赖 | docs/measurements/terminal-render-fidelity.md |
| Foundation URLSession / URLSessionWebSocketTask | 系统框架 | 与 cao-server 的 HTTP 接口和终端 WebSocket 通信 | 必须 | 它本身就是标准库 | 无 | 无额外代价，票 #9 已落地 CAOTransport | 采用 | docs/adr/0003-cao-primary-herdr-core-secondary.md |
| Codable / JSONSerialization | 语言标准库 | 解析 CAO 的 JSON 接口响应与控制帧 | 必须 | 它本身就是标准库 | 无 | 无额外代价 | 采用 | app/Sources/MuseLoopKit/Backend/CAOClient.swift |
| AttributedString（Markdown） | 系统框架 | 输出查看器、memory 面板里渲染 Markdown | 建议 | 系统 API 自带基础 Markdown | 直接显示原始 Markdown 源码 | 系统 API 只覆盖基础语法，无表格、无代码高亮；CAO 的回执本来就以段落与列表为主 | 采用系统 API，不引第三方 Markdown 库（swift-markdown 会拖进 cmark 及一串传递依赖） | docs/adr/0004-third-party-deps-and-terminal-rendering.md |
| SwiftUI Charts | 系统框架 | fleet 视图里的 worker 数量趋势 | 建议 | 它本身就是系统框架 | 用数字卡片代替曲线图 | 只有趋势变曲线，细节看数字 | 采用系统框架 | docs/adr/0004-third-party-deps-and-terminal-rendering.md |
| SwiftUI Canvas（关系图自绘） | 系统框架 | memory 面板的关系图（票 #26） | 待定 | 系统框架能画 | 引第三方 graphview 一类图库 | 自绘力导向约 200 行，只支持节点-边布局；引库要多一个传递依赖，且图形交互仍要自己写 | 先自绘，真不够再引 | docs/adr/0004-third-party-deps-and-terminal-rendering.md |
| Menlo / PingFang SC（系统字体） | 资产 | 终端与代码块的等宽字体 | 必须 | 系统自带 | 自带 JetBrains Mono 字体文件 | 自带字体要处理 OFL 授权与打包体积，收益只有字形差异 | 用系统 Menlo（与 CAO Web 的字体回退一致）+ PingFang SC 回退 | docs/adr/0004-third-party-deps-and-terminal-rendering.md |
| SQLite / CoreData | 系统框架 | 本地持久化 | 不需要 | 能，但用不上 | UserDefaults + 轻量 JSON 文件 | 规格已定：编排状态不落本地，只有 App 状态要存 | 不引入 | docs/adr/0001-native-swiftui-app-on-cao-and-herdr-core.md |
| Yams（YAML） | 第三方库 | workflow 编辑器读写 YAML（票 #34） | 待定 | 能，但不该自己写 | 只读 JSON 描述，Python 源码仍交给 CAO 执行 | workflow 本体是 Python 脚本，App 只做可视化编排；先用 JSON 描述步骤，落地不够再引 Yams | 先不引 | docs/adr/0004-third-party-deps-and-terminal-rendering.md |
| Sparkle 2 | 第三方库 | 自动更新通道：拉 appcast、校验 EdDSA 签名、下载与差量更新、装完替换并重启（票 #82） | 必须（对外分发） | 不能。appcast 协议、更新包签名、防降级、安装替换自己写要重踩 Sparkle 十几年的坑 | 自研更新通道（自己实现 appcast + 签名 + 安装替换） | 自研要先解决签名、防篡改、失败兜底与用户提示，出错就是「用户装不上更新」 | 采用 Sparkle 2.11.0（MIT），官方 SwiftPM 二进制 target | docs/adr/0006-sparkle-auto-update.md |
| SwiftTerm 的传递依赖（swift-argument-parser、swift-png、rarestype/h） | 第三方库 | SwiftTerm 自己的工具链与跨平台图形解码 | 跟随 | 不适用 | 锁 SwiftTerm 版本或本地 vendor 一份 | 实测检出约 70 MB 源码；swift-png 56 MB 只是 Linux/Windows 用的 PNG 解码，macOS 上也要拉 | 跟随 SwiftTerm，不单独处理；App 打包不链进去 | docs/measurements/terminal-render-fidelity.md |

## 现状

App 包（app/Package.swift）目前没有任何第三方依赖，只有 SwiftPM 自带的标准库。
票 #12 引入终端画面时会加上 SwiftTerm 这一条，届时本表由检查
（app/Checks/DependencyInventoryChecks.swift）守着：表里没有的依赖进不来，
表里"采用"的依赖必须真的在 Package.swift 里。

## 检查怎么用

- 本表由 `MuseLoopChecks --dependencies` 校验：列齐全、依据文件存在、
  Package.swift 里的外部依赖与本表"结论"列对得上。
- 终端渲染的实测口径见 docs/measurements/terminal-render-fidelity.md，
  回归由 `MuseLoopChecks --terminal-render` 守着。
- 自动更新用 Sparkle 2（票 #82）：许可与选型依据见
  docs/adr/0006-sparkle-auto-update.md，发布流程见 docs/release/dmg.md。
  ADR 0004 里「除终端渲染外不引第三方库」在自动更新这一条上由 ADR 0006 更新。
