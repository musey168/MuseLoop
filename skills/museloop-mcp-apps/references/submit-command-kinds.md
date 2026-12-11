# submit_command kind 目录

所有会改状态的 UI 手势都走同一个 `submit_command(kind, payload)` 卡点。本参考文档说明
每个 kind、它必填/选填的载荷字段、权限要求，以及它最终路由到的 Backplane 端点。

## 权限要求

| 级别 | 所需权限 | kind |
|------|---------------|-------|
| 标准 | `museloop:write` | `send_message`、`assign`、`create_session` |
| 生命周期 | `museloop:write` | `interrupt`、`pause`、`resume` |
| 破坏性 | `museloop:admin` | `shutdown_session` |

鉴权关闭时（默认），所有权限都隐式授予 —— 每个 kind 都能通过预检查。

## 体积上限

所有载荷都受 16,000 字符上限约束（按 JSON 序列化后的载荷计算）。超限的载荷在路由之前
就被拒绝，并返回结构化错误。

## 标准 kind

### `create_session`

新建一个 museloop 会话，并带上一个 supervisor 终端。

| 字段 | 必填 | 类型 | 说明 |
|-------|----------|------|-------------|
| `agent_profile` | **是** | string | agent profile 名（例如 `"code_supervisor"`） |
| `provider` | 否 | string | 指定 provider（例如 `"claude_code"`） |
| `session_name` | 否 | string | 自定义会话名 |
| `working_directory` | 否 | string | 会话的工作目录 |
| `allowed_tools` | 否 | string | 工具限制清单 |

**路由到：** `POST /sessions`

```json
{
  "kind": "create_session",
  "payload": {
    "agent_profile": "code_supervisor",
    "provider": "kiro_cli",
    "session_name": "my-review"
  }
}
```

### `send_message`

把消息投递到某个 agent 的收件箱（排队，等接收方空闲时送达）。

| 字段 | 必填 | 类型 | 说明 |
|-------|----------|------|-------------|
| `terminal_id` 或 `receiver_id` | **是** | string | 目标终端 ID |
| `message` | **是** | string | 消息内容 |
| `sender_id` | 否 | string | 发送方标签（默认 `"operator"`） |

**路由到：** `POST /terminals/{id}/inbox/messages`

```json
{
  "kind": "send_message",
  "payload": {
    "terminal_id": "abc123",
    "message": "Review the PR and report findings."
  }
}
```

### `assign`

给已有终端发一条直接输入消息（assign 语义）。

| 字段 | 必填 | 类型 | 说明 |
|-------|----------|------|-------------|
| `terminal_id` | **是** | string | 目标终端 ID |
| `message` | **是** | string | 任务消息 |
| `sender_id` | 否 | string | 发送方标签（默认 `"operator"`） |

**路由到：** `POST /terminals/{id}/input`，带 `orchestration_type=assign`

```json
{
  "kind": "assign",
  "payload": {
    "terminal_id": "def456",
    "message": "Implement the pagination feature."
  }
}
```

## 生命周期 kind

### `interrupt`

向前台进程发 SIGINT（Ctrl-C）。

| 字段 | 必填 | 类型 | 说明 |
|-------|----------|------|-------------|
| `terminal_id` | **是** | string | 目标终端 ID |

**路由到：** `POST /terminals/{id}/key`，带 `key="C-c"`

```json
{
  "kind": "interrupt",
  "payload": { "terminal_id": "abc123" }
}
```

### `pause` / `resume`

**尚未支持。** 这两个 kind 会被分类、也会做权限检查，但还没有对应的 Backplane 路由。
它们返回结构化的 `{"success": false, "error": "unsupported"}` 响应。

## 破坏性 kind

### `shutdown_session`

干掉整个 museloop 会话及其所有终端。

| 字段 | 必填 | 类型 | 说明 |
|-------|----------|------|-------------|
| `session_name` | **是** | string | 要关掉的会话名 |

**路由到：** `DELETE /sessions/{name}`

```json
{
  "kind": "shutdown_session",
  "payload": { "session_name": "museloop-my-review" }
}
```

## 错误响应

所有 kind 都返回结构化结果。失败时：

```json
{
  "success": false,
  "kind": "send_message",
  "error": "missing required field: terminal_id"
}
```

常见的错误情形：
- 未知 kind → `"unknown command kind: X"`
- 缺权限 → `"scope museloop:admin required"`
- 缺字段 → `"missing required field: X"`
- 载荷过大 → `"payload too large: N characters exceeds the 16000 limit"`
- 鉴权配置错误 → 关于 `MUSELOOP_AUTH_LOCAL_TOKEN` 的可执行提示
- Backplane 返回 HTTP 错误 → 原文透传的详情字符串
