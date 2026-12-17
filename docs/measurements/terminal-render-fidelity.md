# 终端渲染选型的真实流实测（票 #7）

测什么：终端画面这块，"自己写一个"和"用现成的库"差多少。
样本从哪来：真实 cao-server 的终端 WebSocket 抓下来的原始 PTY 字节，
不是造出来的假数据。

参照实现：SwiftTerm 1.99.6（终端渲染库本体，Apple 平台的 AppKit 视图 + 可无头运行的终端模拟器）。
候选实现：MuseLoopKit 里的"最土方案"——剥离转义序列的纯文本渲染，
代码在 app/Sources/MuseLoopKit/Terminal/PlainTextTerminalRenderer.swift（134 行）。

## 怎么复现

    # 抓真实流（终端 id 是 CAO 的 terminal id）
    swift run --package-path tools/terminal-bench --scratch-path tools/terminal-bench/.build \
        TerminalBench capture <terminalId> app/Fixtures/terminal/codex-tui-stream.bin 4

    # 渲染参照画面（SwiftTerm）
    swift run --package-path tools/terminal-bench --scratch-path tools/terminal-bench/.build \
        TerminalBench screen app/Fixtures/terminal/codex-tui-stream.bin \
        --out app/Fixtures/terminal/codex-tui-screen.txt

    # 两侧对照
    swift run --package-path tools/terminal-bench --scratch-path tools/terminal-bench/.build \
        TerminalBench compare app/Fixtures/terminal/codex-tui-stream.bin

    # 回归检查（不需要 SwiftTerm）
    swift run --package-path app --scratch-path .build MuseLoopChecks --terminal-render

## 样本

| 样本 | 来源 | 字节 | 说明 |
| --- | --- | --- | --- |
| codex-tui-stream.bin | 真实 cao-server 终端 WebSocket（agent 的 codex 全屏 TUI） | 203,784 | 抓 4 秒，含备用屏切换 |
| cli-sgr-stream.bin | 真 PTY（script(1)）跑带颜色的普通命令行 | 246 | 典型 CLI 输出，只有颜色没有定位 |

转义序列普查（TerminalStreamScanner 的输出，与实现无关，流本身的属性）：

- 全屏 TUI：可打印文本 45,392 字节；转义序列 11,584 个（CSI 11,525、OSC 39、其它 20）。
  CSI 分类：SGR(m) 9,990、擦行(K) 951、光标定位(H) 210、模式置位(h) 195、模式复位(l) 155、
  列绝对定位(G) 9、擦屏(J) 4、滚动区(r) 5，其余零星。
- 普通命令行：246 字节，可打印 180 字节，转义序列 4 个，全是 SGR。

## 还原度

参照画面是 SwiftTerm 按 80 列 24 行渲染同一份字节流得到的屏幕。
还原度三个指标：字符召回（字有没有丢）、行覆盖（整行能不能对上）、
整行精确匹配（连空白都一样）。

| 样本 | 字符召回 | 行覆盖 | 整行精确匹配 |
| --- | --- | --- | --- |
| 普通命令行流（246 字节） | 100.0%（133/133） | 90.9%（20/22） | 90.9% |
| 全屏 TUI 流（203,784 字节） | 100.0%（769/769） | 61.1%（11/18） | 61.1% |

读法：
- 普通命令行流上，最土方案确实"顶 90%"——字全在，行也基本对得上；
- 全屏 TUI 流上，字一个不少（召回 100%），但只有六成行能对上，
  因为屏幕布局写在转义序列里（光标定位 210 次、擦行 951 次、备用屏切换），
  丢掉转义序列就等于丢掉布局。

## 吞吐（debug 构建，本机，80 列 24 行网格）

| 实现 | 吞吐 |
| --- | --- |
| 最土纯文本渲染 | 15.8 MB/s |
| SwiftTerm 终端模拟器 | 8.0 MB/s |

最土方案更快，但它快在"什么都不解析"。真实使用里 1 MB/s 量级的终端流两者都够用，
所以吞吐不是选型依据，忠实度才是。

## 依赖成本（引入 SwiftTerm 的代价）

- 源码量：SwiftTerm target 的 Swift 源码 82,242 行。
- 拉取量：连同三个传递依赖共检出约 70 MB
  （SwiftTerm 11 MB、swift-png 56 MB、swift-argument-parser 2.5 MB、rarestype/h 352 KB）。
  swift-png 只是 Linux/Windows 的 PNG 解码用，macOS 上也照样要拉。
- 编译产物：SwiftTerm target 的 debug 中间产物 26 MB。
- 冷构建：全新 scratch path 的全量构建（实测台 + SwiftTerm + App）实测 58.6 秒
  （依赖仓库已在本机缓存，首次拉取另算，见上面的检出量）。
- 自研最土方案的真实代价：369 行 Swift（渲染 134 + 普查 126 + 还原度 109），
  换来的是"普通命令行流九成、全屏 TUI 六成"。

## 结论

1. 终端渲染保留 SwiftTerm：全屏 TUI 流上最土方案只还原 61.1% 的行，
   1:1 复刻 CAO Web UI 做不到；补齐光标定位、擦行、滚动区、备用屏意味着自研 800–1500 行
   并且要长期跟 xterm 的行为差异。
2. 最土方案不白写：留在 MuseLoopKit 里当降级与对照，
   app/Checks/TerminalRenderChecks.swift 用这两份真实流守着它的边界
   （普通命令行流守住九成，全屏 TUI 流守住九成以下）。
3. 决策记录见 docs/adr/0004-third-party-deps-and-terminal-rendering.md，
   完整依赖清单见 docs/dependencies.md。
