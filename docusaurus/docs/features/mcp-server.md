---
sidebar_position: 2
---

# MCP 服务器

museloop 提供两个 MCP 服务器，用于不同场景，另外还提供一套 MCP Apps 界面，用于宿主渲染的集群 UI。

## 两个服务器，两种角色

| 服务器 | 命令 | 谁在用 | 用途 |
|--------|---------|-------------|---------|
| **museloop-mcp-server** | `museloop-mcp-server` | museloop 会话**内部**的智能体 | 智能体间编排（`handoff`、`assign`、`send_message`、`memory_store`、`memory_recall`、`memory_forget`、`load_skill`、`workflow_run`、`workflow_resume`、`workflow_return`） |
| **museloop-ops-mcp** | `museloop-ops-mcp-server` | museloop **外部**的主智能体 | 元管理（安装 profile、启动/监控/关闭会话） |

### museloop-mcp-server（编排工具）

这是 museloop 注入到每个智能体会话里的 MCP 服务器。它提供智能体用来互相协同的编排原语。

**暴露的工具：**

- `handoff` -- 到 worker 的同步委派
- `assign` -- 异步、发出即不管的委派
- `send_message` -- 直接把 inbox 消息投递给另一个终端
- `delete_terminal` -- 清理已结束的 worker
- `memory_store` / `memory_recall` / `memory_forget` -- 持久化的智能体记忆
- `load_skill` -- 运行时取出某个 skill 的完整 markdown 正文
- `answer_user_prompt` -- 回应结构化提示（Hermes）
- `workflow_run` -- 启动一次工作流执行
- `workflow_resume` -- 恢复暂停的工作流
- `workflow_return` -- 从某个工作流步骤返回结果
- `workflow_cancel` -- 取消运行中的工作流
- `emit_ui` -- 向已连接的仪表盘客户端发出 UI 事件
- `find_profiles` -- 搜索可用的智能体 profile

museloop 会话内部的智能体会自动拿到这个服务器。服务器通过 `MUSELOOP_TERMINAL_ID` 环境变量识别调用方。

### museloop-ops-mcp（管理工具）

这个服务器让外部的主智能体（跑在 Claude Code、Claude Desktop 或任意 MCP 客户端里）不必身处某个会话内部，就能管理 museloop 会话。

**暴露的工具：**

- `list_profiles` -- 浏览可用的智能体 profile
- `get_profile_details` -- 查看某个 profile 的完整提示和元数据
- `install_profile` -- 为目标 provider 安装 profile
- `launch_session` -- 启动一个新的 museloop 会话
- `send_session_message` -- 向运行中的终端投递提示
- `get_terminal_status` -- 轮询 worker 直到它结束
- `get_terminal_output` -- 读取 worker 的结果
- `get_session_info` / `list_sessions` -- 监控进度
- `shutdown_session` -- 做完后清理

**配置** -- 加到主智能体的 MCP 配置里（要求 `museloop-server` 运行在 `localhost:9889`）。

Claude Code 用（`.mcp.json`）：
```json
{
  "mcpServers": {
    "museloop-ops-mcp": {
      "command": "uvx",
      "args": ["--from", "git+https://github.com/musey168/museloop.git@main", "museloop-ops-mcp-server"]
    }
  }
}
```

其他 MCP 客户端用等价的 stdio 命令：
```
uvx --from git+https://github.com/musey168/museloop.git@main museloop-ops-mcp-server
```

**典型工作流：**

```
list_profiles → install_profile → launch_session → send_session_message
→ get_terminal_status → get_terminal_output → shutdown_session
```

## MCP Apps -- 宿主渲染的集群 UI

除了浏览器仪表盘，museloop 还能借助 MCP Apps 扩展（SEP-1865）把它的集群 UI 渲染在**任何支持 MCP App 的宿主内部**（Claude Desktop、VS Code GitHub Copilot、ChatGPT、Goose、Postman 等）。

### 视图

| 界面 | URI | 说明 |
|---------|-----|-------------|
| 仪表盘 | `ui://museloop/dashboard` | 会话、终端、provider 状态、集群总览 |
| 智能体详情 | `ui://museloop/agent` | 单个终端：状态、输出尾部、inbox 深度、子智能体 |
| 事件流 | `ui://museloop/event-stream` | 归一化的集群事件组成的紧凑治理滚动条 |
| 拓扑组件 | `museloop://widget/topology` | 原生 JS 的实时事件视图（免构建兜底） |

### 启用 MCP Apps

MCP Apps **默认关闭**，且不改变行为。开启它：

```bash
export MUSELOOP_MCP_APPS_ENABLED=true
museloop-server                  # :9889 上的 REST + SSE /events
museloop-mcp-server              # 为你的宿主注册 MCP App 工具/资源
```

或持久化到 settings.json：
```bash
museloop config set apps.enabled true
```

### MCP App 工具

- `render_dashboard` / `render_agent_view` -- 返回供宿主渲染的快照 HTML
- `museloop_fetch_history` -- 从环形缓冲区重放归一化事件
- `subscribe_events` -- 返回实时 SSE 端点描述符
- `submit_command` -- 唯一的变更收口点（归类、校验作用域、路由）

### 安全

配置了 IdP 时，可选的 OAuth 2.1 作用域（`museloop:read` / `museloop:write` / `museloop:admin`）管控变更操作。没有认证时，该界面默认仅限 localhost。
