---
sidebar_position: 1
---

# Handoff 模式

`handoff` MCP 工具提供同步任务派发。调用方智能体会阻塞，直到被派发的智能体完成并返回输出。

## MCP 工具签名

```
handoff(
  agent_profile: str,    # 必填。agent profile 名称
  message: str,          # 必填。任务消息
  timeout: int = 600,    # 可选。等待秒数（1-3600）
  working_directory?: str,  # 可选。仅当 MUSELOOP_ENABLE_WORKING_DIRECTORY=true 时
  engine?: str,          # 可选。显式指定 Kiro 引擎（v2 或 v3；kas 是 v3 的别名）
  model?: str,           # 可选。覆盖智能体的模型
  use_worktree?: bool,   # 可选。给被派发方单开一个 git worktree
  target_host?: str,     # 可选。派到别的节点
  description?: str      # 可选。给被派发方的职责说明（最多 64 个 Unicode 码点）
)
```

| 参数 | 必填 | 说明 |
|-----------|----------|-------------|
| `agent_profile` | 是 | 为被派发方启动的 agent profile |
| `message` | 是 | 发给被派发方的任务描述 |
| `timeout` | 否 | 等待完成的秒数（1-3600，默认 600） |
| `working_directory` | 否 | 设置被派发方的工作目录（需要 `MUSELOOP_ENABLE_WORKING_DIRECTORY=true`） |
| `engine` | 否 | 显式指定 Kiro 引擎（`v2` 或 `v3`；`kas` 是 `v3` 的别名） |
| `model` | 否 | 覆盖智能体的模型 |
| `use_worktree` | 否 | 给被派发方单开一个 git worktree，而不是共用调用方的检出 |
| `target_host` | 否 | 把被派发方派到别的节点 |
| `description` | 否 | 给被派发方的职责说明（最多 64 个 Unicode 码点） |

## 行为

1. 调用方智能体通过 `museloop-mcp-server` 调用 `handoff`
2. museloop 用指定的 agent profile 创建一个**新终端**
3. 任务消息发送到该终端
4. 调用方智能体**阻塞**，直到被派发方完成
5. 被派发方的输出返回给调用方智能体
6. 调用方智能体带着结果继续执行

## 何时使用

- 存在顺序依赖的任务
- 调用方智能体必须先拿到结果才能继续时
- 输出要喂给下一步的代码评审或重构工作流

## 示例

一个需要先重构某个模块才能继续的智能体：

```json
{
  "tool": "handoff",
  "arguments": {
    "agent_profile": "developer",
    "message": "Refactor the database module to use connection pooling. Return the list of changed files."
  }
}
```

调用方智能体等待重构结束并拿到结果，然后再往下走。

:::note[`working_directory` 默认关闭]
只有当 MCP server 设置了 `MUSELOOP_ENABLE_WORKING_DIRECTORY=true` 时，工具上才会注册
`working_directory` 参数。默认配置下它不在工具 schema 里，因此传入它属于校验错误，
而不是一个被忽略的参数。
:::
