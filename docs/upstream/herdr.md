# herdr 后端

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

在使用 Herdr 桌面应用？参见 [Herdr 应用后端](herdr-app.md)。

museloop 的默认后端是 [tmux](tmux.md)。对于智能体负载，museloop 还支持 [herdr](https://herdr.dev/)——一个专为 AI 编程助手设计的、终端原生的智能体运行时与多路复用器。

关键区别在于：tmux 没有「智能体状态」的概念，因此 museloop 必须轮询终端输出并匹配正则表达式，才能判断智能体何时空闲。herdr 暴露了一套 Unix socket API，可实时发出状态事件（`working`、`idle`、`done`、`blocked`）。这彻底消除了轮询，并实现即时收件箱投递。

## tmux 与 herdr 对比

| | tmux | herdr |
|---|---|---|
| 状态检测 | 轮询 `capture-pane` 输出 + 正则匹配 | 原生 socket 事件（`idle`、`done`、`blocked`） |
| 收件箱投递 | 看门狗每 5 秒轮询一次，命中空闲模式即投递 | 事件驱动：状态一变立即投递 |
| 会话标识 | 从窗格内容推断 | 原生按窗格跟踪 |
| 接入智能体 | `tmux attach -t <session>` | `herdr attach` 或 herdr TUI |
| 成熟度 | 稳定、经过充分测试的默认选项 | 实验性 |

若你追求更低的智能体间消息延迟和原生的智能体生命周期跟踪，选 herdr；若你想要稳定、久经考验的默认方案，选 tmux。

## 前置条件

1. **已安装 herdr** 且在 `$PATH` 中可用。安装说明见 [herdr.dev](https://herdr.dev/)。
2. 针对所配置会话运行的 **herdr server**。若会话 socket 不存在，museloop 会自动
   启动它，因此预启动是可选的。当由 systemd 管理 herdr 时，请在 `settings.json` 中把
   `terminal.herdr_auto_start` 设为 `false`；此时 museloop 遇到 socket 缺失会直接
   拒绝，而不是自行启动服务。要自己启动（或接入）它：

```bash
herdr                        # default session name
herdr --session museloop          # explicit session name (recommended)
```

## 配置

在 `~/.aws/museloop/settings.json` 中设置 `terminal.backend`：

```json
{
  "terminal": {
    "backend": "herdr"
  }
}
```

可选地指定 herdr 会话名（默认为 `"museloop"`）：

```json
{
  "terminal": {
    "backend": "herdr",
    "herdr_session": "my-session"
  }
}
```

完整 schema、`MUSELOOP_TERMINAL_BACKEND` / `MUSELOOP_HERDR_SESSION` 环境变量以及 `museloop config` 命令行工具，见 [configuration.md](configuration.md#终端后端terminal)。

## 启动

在 `settings.json` 中设置好 `terminal.backend` 后，用与 tmux 相同的方式启动服务器——museloop 会自动识别后端并连接到 herdr：

```bash
museloop-server
```

若不想改 `settings.json`，也可以用 `--terminal` 选择 herdr：

```bash
museloop-server --terminal herdr
```

`--terminal` 标志（`tmux` 或 `herdr`）会在本次运行中覆盖 `settings.json` 里的 `terminal.backend`。若设置了 `herdr_session` 名称，它仍从 `settings.json` 读取。

## 查看与接入

```bash
# List active museloop sessions
museloop session list

# Attach to the herdr TUI (shows all workspaces and tabs)
herdr --session museloop

# Attach to a specific museloop session
museloop session attach <session-name>
```

## 工作原理

museloop 把自己的概念映射到 herdr 原语：

| museloop 概念 | herdr 原语 |
|---|---|
| 会话（如 `museloop-my-task`） | 工作区（以会话名做标签） |
| 终端 / 窗口（如 `conductor-a1b2`） | 工作区内的标签页（以窗口名做标签） |

### 事件驱动的收件箱投递

`HerdrInboxService` 启动时连接 herdr Unix socket，并在一次 `events.subscribe` 调用中同时订阅：每个受管窗格的 `pane.agent_status_changed`（会与实时快照做校验），以及广播式的 `pane.updated`（兼容更旧的 herdr 版本）。当窗格状态转为 `idle` 或 `done` 时，待投递的收件箱消息会立刻送达。herdr 每个连接只允许一次 `events.subscribe`，因此后注册的窗格需通过一次有意为之的重连来接入；订阅响应会被读取，一旦订阅被拒绝，就明确地让本次连接尝试失败，而不是静默降级为 30 秒一次的校准扫描。投递日志行会带上触发来源（`trigger: herdr-event`、`herdr-settle`、`settled-sweep`、`reconcile-sweep`、`opencode-poll`），因此事件通道失效时能在日志中看出。

> 关于 `pane.updated`：截至 herdr 0.9.x，它在其他窗格变化（如智能体名称/标题）时仍会触发，但智能体状态切换时不再触发，这正是承载投递的是逐窗格的 `pane.agent_status_changed` 订阅的原因。广播订阅仅为 herdr ≤0.8 保留——在那些版本里状态正是由它承载的。

### 启动与重连行为

服务器启动时（或 socket 断连后重连时）：

1. **启动清理**——把数据库中所有终端记录与实时 herdr 标签页交叉核对，删除上一次服务器非正常退出遗留的幽灵记录。
2. **重连校准**——从内存映射中清除失效的窗格订阅，只对仍然存活的窗格重新订阅。
3. **生命周期事件**——订阅 `pane.closed` 与 `workspace.closed` 事件，以便在智能体退出或会话结束时实时清理。

socket 连接在断连时使用指数退避（1 秒到 30 秒）。

## 切回 tmux

从 `settings.json` 中删除 `terminal`，或显式设置：

```json
{
  "terminal": {
    "backend": "tmux"
  }
}
```

重启 museloop 服务器。已有的 herdr 会话不受影响（它们继续在 herdr 中运行）。新会话将改建在 tmux 中。

## 故障排查

### 服务器重启后 `museloop session list` 看不到任何会话

上一次运行遗留的幽灵数据库记录已被清理。这是预期行为。重启服务器，并查看日志中是否有：

```
Startup DB cleanup: removed N ghost terminal(s)
```

如果会话确实正在 herdr 中运行，它们会在下一次 `museloop launch` 时被重新发现。

### 在 herdr 中可见但在 museloop 中不可见

museloop 服务器可能连到了错误的 herdr 会话。确认 `settings.json` 中的 `terminal.herdr_session` 与 herdr 实际运行的会话一致：

```bash
# Check which session herdr is using
herdr workspace list                        # default session
herdr --session museloop workspace list          # named session
```

### museloop 日志中出现 socket 连接错误

museloop 服务器启动前 herdr 必须已在运行。如果看到 socket 错误：

1. 确认 herdr 正在运行：`herdr --session museloop workspace list`
2. 若未运行，启动它：`herdr --session museloop`
3. 重启 museloop 服务器：`museloop-server`

默认 socket 路径由会话名推导得出。如果你使用非默认的 `herdr_session`，请确保启动 herdr 时带了匹配的 `--session` 标志。
