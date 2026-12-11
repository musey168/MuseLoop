---
sidebar_position: 2
---

# 会话

会话是 museloop 里最基本的运行时单位。每个会话是一个 **tmux 会话**，里面有一个或多个终端窗口，每个窗口跑一个独立的 AI 智能体进程。

## 结构

```
tmux session: museloop-my-project
├── window 0: supervisor  (code_supervisor profile, kiro_cli provider)
├── window 1: worker-a    (developer profile, claude_code provider)
└── window 2: worker-b    (reviewer profile, codex provider)
```

- **会话**把相关的智能体终端归在同一个 tmux 会话下（前缀 `museloop-`）。
- 每个**终端**（tmux 窗口）都有唯一的 8 位十六进制 `MUSELOOP_TERMINAL_ID`，以环境变量形式设置。
- 服务端靠 `MUSELOOP_TERMINAL_ID` 路由消息、跟踪状态、协调编排。

## 会话生命周期

```
museloop launch ──▶ Session Created ──▶ Active (agents running)
                                        │
                            ┌────────────┼────────────┐
                            ▼            ▼            ▼
                       Workers      Workers      Supervisor
                       spawned      complete     completes
                            │            │            │
                            └────────────┼────────────┘
                                         ▼
                              museloop shutdown ──▶ Terminated
```

1. **已创建** —— `museloop launch --agents <profile>` 拉起一个 tmux 会话，并初始化 supervisor 终端。
2. **活跃** —— supervisor 在运行，可用 `handoff`/`assign` 拉起 worker，并处理任务。
3. **已终止** —— `museloop shutdown --session museloop-<name>` 杀掉 tmux 会话并清理资源。

## 终端状态检测

每个终端的状态由 **StatusMonitor** 检测，它分析运行中 CLI provider 的输出模式。状态取值：

| 状态 | 含义 |
|--------|---------|
| `IDLE` | 智能体在等输入（显示提示符） |
| `PROCESSING` | 智能体正在生成回复（转圈指示可见） |
| `WAITING_USER_ANSWER` | 智能体正在显示权限/选择提示 |
| `COMPLETED` | 智能体回复完毕，回到提示符 |
| `ERROR` | 智能体遇到错误，或输出无法识别 |
| `UNKNOWN` | 状态无法判定（例如终端刚创建，或还没抓到输出） |

状态检测是 **provider 相关的**——每个 provider 针对自己 CLI 的输出格式实现模式匹配。StatusMonitor 维护一份 8 KB 的滚动终端输出缓冲，在静默时（输出停止后）与上升沿（静默之后输出恢复时）重新判定状态，用去抖的边沿检测避免 TUI 重绘期间出现误判的状态跳变。

### 粘性状态

终端一旦到达“就绪”状态（IDLE、COMPLETED、WAITING_USER_ANSWER、ERROR），状态就被**锁定**——在明确发出新输入之前，不会回退到 PROCESSING。这样能避免 TUI 重绘造成的误判跳变。

## 会话管理命令

```bash
# 列出活跃会话
museloop session list

# 查看 conductor 状态与最近输出
museloop session status museloop-<session-name>

# 一并列出 worker 终端状态
museloop session status museloop-<session-name> --workers

# 发消息并等待完成
museloop session send museloop-<session-name> "Implement the login page"

# fire-and-forget（不等待）
museloop session send museloop-<session-name> "Run the tests" --async

# 带超时等待
museloop session send museloop-<session-name> "Deploy to staging" --timeout 120

# 拉起新会话
museloop launch --agents code_supervisor

# 无头模式拉起（不 attach tmux，跑完即返回）
museloop launch --agents code_supervisor --headless --yolo \
  --session-name my-task "Build the authentication module"

# 关闭指定会话
museloop shutdown --session museloop-my-task

# 关闭全部 museloop 会话
museloop shutdown --all
```

## 角色

终端通过其 agent profile 的 `role` 字段获得角色：

| 角色 | 用途 | 默认工具权限 |
|------|---------|---------------------|
| **supervisor** | 协调其他智能体，分派工作 | `@museloop-mcp-server`, `fs_read`, `fs_list` |
| **developer** | 实现任务，写代码 | `@builtin`, `fs_*`, `execute_bash`, `web_fetch`, `@museloop-mcp-server` |
| **reviewer** | 审查代码，给出反馈 | `@builtin`, `fs_read`, `fs_list`, `@museloop-mcp-server` |

- `@museloop-mcp-server` 打包了全部编排工具（`handoff`, `assign`, `send_message`, `delete_terminal`, `memory_store`, `memory_recall`, `memory_forget`, `load_skill`, `workflow_run`, `workflow_resume`, `workflow_return`, `emit_ui`, `find_profiles`, `workflow_cancel` 等）
- `@builtin` 映射到全部 provider 原生工具（底层 CLI 智能体本身暴露的工具）。

自定义角色可在 `settings.json` 的 `agents.roles` 下定义。

## 接入会话

因为会话就是标准 tmux，你随时可以 attach：

```bash
# 列出全部 museloop 会话
tmux list-sessions | grep museloop-

# attach 上去实时观察智能体
tmux attach -t museloop-my-project

# 在 tmux 内切换窗口
# Ctrl-b w  （窗口选择器）
# Ctrl-b n  （下一个窗口）
# Ctrl-b p  （上一个窗口）
```

这让 **human-in-the-loop** 工作流成为可能——你可以直接在 worker 的终端里打字引导它、回答权限提示，或补充上下文。

## 终端恢复

一次 `handoff` 成功完成后，worker 终端会被自动删除。但它的 scrollback 和元数据会保存到 `~/.aws/museloop/logs/terminal/`，供你恢复出来调试：

```bash
museloop terminal restore <terminal_id>
```

这会在原会话里重建该窗口，并带回保存的 scrollback 内容。
