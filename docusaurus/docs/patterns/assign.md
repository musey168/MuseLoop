---
sidebar_position: 2
---

# Assign 模式

`assign` MCP 工具提供异步任务派发。supervisor 智能体把任务派发给一个新的 worker 智能体，然后继续自己的工作，不等结果。

## MCP 工具签名

```
assign(
  agent_profile: str,    # 必填。agent profile 名称
  message: str,          # 必填。任务消息
  working_directory?: str,  # 可选。仅当 MUSELOOP_ENABLE_WORKING_DIRECTORY=true 时
  engine?: str,          # 可选。显式指定 Kiro 引擎（v2 或 v3；kas 是 v3 的别名）
  model?: str,           # 可选。覆盖智能体的模型
  use_worktree?: bool,   # 可选。给 worker 单开一个 git worktree
  target_host?: str,     # 可选。派到别的节点
  description?: str,     # 可选。给 worker 的职责说明（最多 64 个 Unicode 码点）
  expect_callback?: bool # 可选。默认 true：worker 转空闲而未回复时转发它最后一段回复
)
```

| 参数 | 必填 | 说明 |
|-----------|----------|-------------|
| `agent_profile` | 是 | 为 worker 启动的 agent profile |
| `message` | 是 | 发给新 worker 的任务描述 |
| `working_directory` | 否 | 设置 worker 的工作目录（需要 `MUSELOOP_ENABLE_WORKING_DIRECTORY=true`） |
| `engine` | 否 | 显式指定 Kiro 引擎（`v2` 或 `v3`；`kas` 是 `v3` 的别名） |
| `model` | 否 | 覆盖智能体的模型 |
| `use_worktree` | 否 | 给 worker 单开一个 git worktree，而不是共用调用方的检出 |
| `target_host` | 否 | 把 worker 派到别的节点 |
| `description` | 否 | 给 worker 的职责说明（最多 64 个 Unicode 码点） |
| `expect_callback` | 否 | 默认 `true`。worker 转空闲而未回复时，转发它最后一段回复 |

## 行为

1. supervisor 智能体通过 `museloop-mcp-server` 调用 `assign`
2. museloop 用指定的 agent profile 创建一个**新终端**
3. 任务消息发送到该终端
4. supervisor **立即继续**，不等待
5. worker 与 supervisor 在同一个会话里异步运行（作为独立的终端）
6. worker 通过 `send_message` 回报 —— museloop 会在任务消息末尾追加一段说明，
   告诉 worker 该向哪个终端回复

## 何时使用

- 可以并行运行的独立任务
- 耗时较长、又不宜阻塞 supervisor 的操作
- 扇出工作流（一个 supervisor，多个 worker）

## 示例

一个在编排代码评审的 supervisor 智能体可能会这样调用：

```json
{
  "tool": "assign",
  "arguments": {
    "agent_profile": "developer",
    "message": "Run integration tests for the auth module and report results"
  }
}
```

worker 独立执行的同时，supervisor 继续做自己的事。
