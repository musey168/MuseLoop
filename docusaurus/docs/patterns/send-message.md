---
sidebar_position: 3
---

# Send Message 模式

`send_message` MCP 工具用于智能体之间的直接通信。它把消息发给一个已经在运行的智能体会话，不创建新终端。

## MCP 工具签名

```
send_message(
  message: str,                # 必填。消息内容
  receiver_id?: str = None,    # 可选。目标终端 ID（8 位十六进制）。省略时路由到调用方的父级。
  expect_reply?: bool = False  # 可选。终端转空闲而未回复时，转发它最后一段回复
)
```

| 参数 | 必填 | 说明 |
|-----------|----------|-------------|
| `message` | 是 | 要投递的消息内容 |
| `receiver_id` | 否 | 目标终端 ID（8 位十六进制）。省略时路由到调用方的父级。 |
| `expect_reply` | 否 | 默认 `false`。终端转空闲而未回复时，转发它最后一段回复 |

## 行为

1. 发送方智能体通过 `museloop-mcp-server` 调用 `send_message`
2. 消息投递到目标智能体的收件箱
3. **不会创建新终端** —— 目标必须已经在运行
4. 目标智能体下次检查收件箱时，会在自己的上下文里收到这条消息
5. 这对发送方是非阻塞的

## 何时使用

- 已经在运行的同伴智能体之间的协同
- 在不派发新工作的前提下提供上下文或状态更新
- 多智能体工作流里的实时通信
- 把结果回报给 supervisor

## 对应的 CLI 用法

在终端里，人可以用下面的命令给运行中的会话发消息：

```bash
museloop session send <session_name> "<message>"
```

## 示例

一个 worker 智能体把结果回报给它的 supervisor：

```json
{
  "tool": "send_message",
  "arguments": {
    "message": "Integration tests passed. 42 tests run, 0 failures.",
    "receiver_id": "a1b2c3d4"
  }
}
```

省略 `receiver_id` 时，消息会自动路由到创建这个 worker 的终端（通过 `handoff` 或 `assign`）：

```json
{
  "tool": "send_message",
  "arguments": {
    "message": "Task complete. Auth module implemented with OAuth2 support."
  }
}
```
