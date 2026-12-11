---
name: museloop-session-management
description: 查找可用的 museloop 助手 profile，并与运行中 museloop 会话的 conductor 和
  worker 终端通信，包括解开卡住的 worker。需要选择 profile 来启动、给 worker 发消息或
  解卡、排查卡住的会话时使用。关于启动前检查、启动、会话命令、状态、委派和安全，
  先跑 `museloop --skill`。
---

# museloop 会话管理

## 操作 museloop

跑 `museloop --skill` 拿到 museloop 操作指南：启动前检查、启动、会话命令、状态、
委派和安全。准确的语法看 `museloop <group> --help`。

助手发起的每次启动都适用两条规则：

- 用 `--auto-approve`。它跳过确认提示，并且不改动 profile 的工具策略；
  该策略是否被执行取决于 provider（看启动时打印的 `Enforcement:` 行）。
  `--yolo` 同样跳过提示，但它会解除所有工具限制，于是助手可以跑任何命令，
  包括 `aws`、`rm` 和 `curl`。只在用户要求时才用 `--yolo`。
- 如果 `museloop` 命令连不上服务端，用
  `curl -sf http://localhost:9889/health` 确认一下。

上报的状态是从渲染出来的终端画面推断的，所以可能与实际不符。在告诉用户「就绪」「有进展」
或「已完成」之前，用一次输出读取来印证状态；见 `museloop-session-liveness` 技能。

## 发现可用 profile

profile 是 museloop 层面的实体，用 `museloop install` 安装，与跑它们的 CLI provider 无关。
找可用 profile：

| 来源 | 命令 |
|------|------|
| 所有可用 profile，附带每个是从哪儿解析来的 | `museloop profile list`（不需要服务端），或 `curl -sf http://localhost:9889/agents/profiles` |
| 匹配某个关键词的 profile | `museloop profile find "<keywords>"` |
| 只看自定义 / 本地 profile 文件 | `ls ~/.museloop/agent-store/` |
| 用 `museloop install <name>` 装的 profile | `ls ~/.museloop/agent-context/` |
| profile 安装与关键词发现 | 见[助手 profile 安装](https://github.com/musey168/museloop/blob/main/docs/agent-profile.md#installation)和[profile 发现](https://github.com/musey168/museloop/blob/main/docs/agent-profile.md#profile-discovery) |
| provider 原生列表（仅 `kiro_cli`） | `kiro-cli agent list`，有用是因为 museloop 会把 profile 镜像到 `~/.kiro/agents/` |

`museloop profile list` 和那个 HTTP 接口返回的是同一份列表。发现流程先扫本地存储
（`agent-store/`），再扫 provider 专属目录（包括 `agent-context/`），再扫设置里的额外目录，
最后才扫内置的打包存储。先匹配到的赢，所以本地副本会遮蔽同名的内置 profile。
每一项都有个 `source` 标签，写明它是从哪儿来的。

profile 按 frontmatter 里的 `provider:` 运行，除非 `--provider` 覆盖它；默认是 `kiro_cli`。
provider ID 看 `museloop install --help`。

拿不准该用哪个 profile 就问用户，别猜。

## worker 通信

会话内部，conductor 通过两个 MCP 工具跟 worker 说话，下面会讲到。

**优先通过 conductor 通信**（`museloop session send SESSION "msg"`），而不是直接对 worker
终端说话。绕过 conductor 会让它手上没有「问了什么、答了什么」的状态，容易乱。两个例外：
解开卡住的 worker，以及给异步常驻 worker 追问（见下文）。

**handoff**（阻塞）——conductor 发出任务，等到 worker 到达 `COMPLETED` 状态，然后读取输出。
超时时 worker 还在跑——只是 conductor 不等了。

**assign**（非阻塞）——conductor 发出任务后立即返回。预期 worker 做完时调用
`send_message` 回 conductor 的终端 ID。每个终端只知道自己那一个 ID，靠
`$MUSELOOP_TERMINAL_ID`。

默认 conductor 用同步方式（handoff）。你也可以在发任务时明确要求它用异步还是同步协议。

异步 worker（assign）做完任务后仍然活着，可以回答追问——适合持续调查：你要反复问同一个
worker。这种情况下直接给 worker 终端发消息是合适的：
```bash
museloop session send SESSION "<follow-up question>" --terminal <worker-terminal-id>
```

## Kiro SOP 工作流

在 `kiro_cli` provider 上做 SOP 驱动的工作时，先发 `/prompts` 看看有哪些可用的 SOP，
再发加上 `@` 前缀的匹配 SOP 名字（例如 `@my-sop-name`），然后发任务。每条都作为独立消息发送，
并在它们之间等待 `completed` 状态。

## 常见错误

**工作目录错了**——助手找不到文件，构建失败，报错还莫名其妙。
给 `--working-directory` 传一个带单引号的绝对路径。路径不对没法在不停机的情况下补救；
路径不清楚就问用户。

**为了避开提示而用 `--yolo`**——`--auto-approve` 已经跳过确认提示。
`--yolo` 还会解除所有工具限制，而任务几乎从不需要这样。

**conductor 卡住**——conductor 在等一个不再响应的 worker。先查 worker 的状态，再决定：
提示它继续并把结果发回来，或者在它已经完成时让它重发。绝不重新委派可能还在跑的工作——
那会造成重复劳动。
```bash
museloop session status SESSION --workers
museloop session status SESSION --terminal <worker-terminal-id>
museloop session send SESSION "continue your work, then send results to terminal <conductor-terminal-id>" --terminal <worker-terminal-id>
```
从 `museloop session status SESSION --json` 拿到 conductor 的终端 ID。
