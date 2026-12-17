# 第三方依赖：只留终端渲染库，其余一律用系统能力

## Context

MuseLoop 桌面 App 是原生 SwiftUI 应用。第一版要复刻 CAO Web UI 2.5.5 的全部面板，
其中"终端实时画面"必须把 CAO 推的 PTY 原始字节画成终端画面。
终端渲染是这个 App 里唯一一处系统框架不够用、必须自己选三方库的地方，
其余能力（HTTP、WebSocket、JSON、Markdown、图表、持久化）系统都够用。

选型不能拍脑袋：本机就跑着真实 cao-server 与真实 agent，
终端画面又是复刻里最见不得差别的一块，所以必须拿真实终端流实测。

## Decision

1. **终端渲染保留 SwiftTerm**，票 #12 引入 App 依赖。
   依据：拿真实 cao-server 终端 WebSocket 的字节流实测，
   自研的"最土方案"（剥离转义序列的纯文本渲染，实现在
   app/Sources/MuseLoopKit/Terminal/PlainTextTerminalRenderer.swift）
   在全屏 TUI 流上只还原出 50%–61% 的行，屏幕布局还原不了，
   而复刻基准要求 1:1；补齐光标定位、擦行、滚动区、备用屏意味着自研约 800–1500 行，
   还要长期跟 xterm 行为差异。
   实测报告见 docs/measurements/terminal-render-fidelity.md。
2. **除终端渲染外不引第三方库**。HTTP 与终端 WebSocket 用 Foundation 的
   URLSession / URLSessionWebSocketTask，JSON 用 Codable，
   Markdown 用 AttributedString 的系统支持，图表用 SwiftUI Charts，
   关系图先用 SwiftUI Canvas 自绘，本地状态用 UserDefaults 加轻量 JSON。
3. **不自带 JetBrains Mono 字体**。终端与代码块用系统 Menlo（与 CAO Web 的字体回退一致），
   中日韩字形用 PingFang SC 回退。自带字体要多处理 OFL 授权与打包体积，收益只有字形差异。
4. **依赖清单落在 docs/dependencies.md，由检查守着**：
   清单里没有的依赖进不来，清单里"采用"的第三方依赖必须真的出现在 app/Package.swift 里。

## Considered Options

- **自研终端渲染器（替换 SwiftTerm）**：最土版本已实测，行覆盖 50%–61%，做不到 1:1 复刻；
  要做到还得实现光标定位、擦除、滚动区、备用屏、Kitty 键盘协议等，
  800–1500 行起步，且长期追 xterm 差异。弃用。
- **WKWebView 里嵌 xterm.js**：等于回到 Electron 路线，ADR 0001 已经否掉。弃用。
- **用 cao-server / hc 已经渲染好的屏幕文本**（GET /terminals/{id}/output 或 hc read）：
  能省掉渲染器，但那是服务端按它自己的尺寸渲染的，
  用户在 App 里改窗口大小就不同步，而且拿不到颜色与光标位置。只能当兜底，不能当主路径。
- **引第三方 Markdown 库（swift-markdown）**：拖进 cmark 与一串传递依赖，
  而 CAO 的回执本来就以段落和列表为主，系统 AttributedString 够用。暂不引。
- **引第三方关系图库**：先自绘力导向，真不够再引。

## Consequences

- App 包多一条外部依赖（SwiftTerm），它自己再拖三个传递依赖，
  检出约 70 MB 源码；换来的是终端画面 1:1 复刻。
- tools/terminal-bench 是开发期实测台，依赖 SwiftTerm 做参照实现，
  不进 App 包、不进打包产物。
- 最土方案没有白写：它留在 MuseLoopKit 里当降级与对照，
  app/Checks/TerminalRenderChecks.swift 用真实流守着它的边界。
- 新增依赖要先改 docs/dependencies.md，CI 检查会拦。
