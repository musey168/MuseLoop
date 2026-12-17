# 终端实时画面用 SwiftTerm 1.99.6，精确锁版本

终端实时画面（只读）用 SwiftTerm 渲染。版本精确锁到 **1.99.6**，不是 `from:` 范围：票 #7 的参照快照（`tools/terminal-bench` 的样本与参照画面）绑定在这个版本上，换版本就要重生成参照。

App 包自己的 `swift-tools-version` 保持 6.0：SwiftPM 按每个包自己的 manifest 版本加载依赖，App 包不用跟着升到 6.2。实测（Swift 6.3.2）解析与构建都通过。

只读范围：这一票只连流、只渲染。输入帧（`{"type":"input"}`）与尺寸帧（`{"type":"resize"}`）、断线重连（票 #14）、滚动跟随与选中文本交互都不在这一票里。

## Considered Options

- 自己写纯文本渲染器。弃用：票 #7 实测，真实 agent TUI 流的行覆盖只有 61.1%，做不到 1:1 复刻。
- 用 `from: "1.99.6"` 这类范围版本。弃用：升级会让参照快照失配，屏幕内容与票 #7 的实测结论对不上。
- 一开始就把输入与尺寸一起做。弃用：票 #13 单独立票，这一票保持只读，边界清楚。

## Consequences

- App 依赖多一个 SwiftTerm（源码 8.2 万行、依赖约 70 MB，冷构建 58.6 秒，票 #7 实测）。
- 升级 SwiftTerm 必须同时重生成票 #7 的参照快照与实测结论。
- 终端 WebSocket 的连接失败原因在 `TerminalStreamError` 里统一翻成人话：服务端在 accept 之前的四道闸（回环白名单、Origin 校验、鉴权、terminal 是否被回收）各有固定关闭码，accept 之后还有 terminal 不存在与 attach 失败两种。
