---
name: agui-author
description: 通过 `emit_ui` MCP 工具为 agent 编写实时仪表盘界面。发出六种白名单组件之一
  （approval_card、choice_prompt、diff_summary、progress、metric、agent_card）并附上 JSON
  props，任何处理 museloop `museloop.generative_ui` 事件的仪表盘都能渲染。当你希望操作者直接
  看到一个决策、一份改动差异或一段状态读数，而不是去翻终端文本时使用。用户说"在仪表盘上显示
  这个"、"在界面里让我确认"、"渲染一张进度卡片"时也要用。任意 HTML/标记会被拒绝。
---

# 基于 AG-UI 编写生成式界面

museloop 暴露一条 **AG-UI** 1.0 流（`GET`/`POST /agui/v1/stream`），任何 AG-UI 客户端都能消费
它——CopilotKit、AG-UI Dojo，或者一个普通的 `EventSource`。你的 UI 意图会以名为
`museloop.generative_ui` 的 AG-UI `CUSTOM` 事件搭这条流，所以只有处理该名字的仪表盘才会渲染
（`examples/ag-ui/` 下的 museloop 示例就是这样）。作为 agent，你可以通过 `emit_ui` MCP 工具往
这条流上推一个**声明式 UI 意图**。操作者看到的是渲染好的卡片，不是原始文本——而且因为每个
provider 的意图渲染方式一致，他分不出（也不需要分）哪张卡片是哪个 CLI agent 产生的。

服务端必须开启该能力（`MUSELOOP_AGUI_ENABLED=true` 或 `MUSELOOP_MCP_APPS_ENABLED=true`
——两个入口共用同一个事件源）。未开启时，`emit_ui` 返回
`{"ok": false, "reason": "AG-UI surface disabled…"}`——把它当成空操作，不是错误。

## 安全模型（为什么调用它总是安全的）

你只能发出**白名单内的**具名组件，配上 JSON props。这里**没有 HTML、没有 script、没有 `eval`、
没有 iframe**。意图在进入流之前会在**服务端**按白名单校验：

- **白名单外**的组件（例如 `iframe`、`script`）会被**拒绝**——工具抛出 `ValueError`，
  不会有任何东西被渲染。
- `props` 必须**可 JSON 序列化**，并且**上限 8 KB**——超限或无法序列化的载荷会在 `emit_ui`
  边界被**拒绝**（HTTP 400，工具抛出 `ValueError`），所以坏载荷永远到不了总线。
- 服务端未开启 AG-UI 入口时，工具会**优雅降级**（不报错）——所以调用它不会造成致命后果。
- AG-UI 流**按约定只带元数据**：绝不要把消息正文、凭据或文件内容放进 props。只引用路径，
  不放内容。

## 工具

```
emit_ui(component: str, props: dict) -> {"ok", "event_id", "component"}
```

`component` 必须是以下之一：`approval_card`、`choice_prompt`、`diff_summary`、`progress`、
`metric`、`agent_card`。

## 组件选择

下面的 props 是符合规范的客户端渲染器会显示的内容；多出来的未知键会被忽略，不会被拒绝。

| 组件 | 使用场景… | Props |
|---|---|---|
| `approval_card` | 需要人先批准或驳回某个有风险的动作，你才能继续 | `title`（str）、`detail`（str，可选）、`risk`（`"low"`/`"medium"`/`"high"`，可选） |
| `choice_prompt` | 想让操作者在若干选项中挑一个 | `question`（str）、`choices`（`{"label", "value"}` 列表或纯字符串） |
| `diff_summary` | 改了文件，想快速审阅 | `title`（str）、`files`（`{"path", "additions", "deletions"}` 列表） |
| `progress` | 某个耗时步骤正在跑 | `label`（str）、`value`（0.0–1.0；不定进度条时省略） |
| `metric` | 想显示单个数字 | `label`（str）、`value`（str/number）、`unit`（str，可选） |
| `agent_card` | 想在集群视图里表明自己的身份与状态 | `name`（str）、`provider`（str）、`status`（str，可选） |

## 示例

```python
# Gate a risky action on human approval.
emit_ui("approval_card", {
    "title": "Deploy to production?",
    "detail": "3 files changed, 1 DB migration",
    "risk": "high",
})

# Ask the operator to choose.
emit_ui("choice_prompt", {
    "question": "Which base branch?",
    "choices": [{"label": "main", "value": "main"},
                {"label": "release", "value": "release"}],
})

# Summarize a change set.
emit_ui("diff_summary", {
    "title": "Refactor auth",
    "files": [{"path": "security/auth.py", "additions": 74, "deletions": 3}],
})

# Show progress / a metric / your identity.
emit_ui("progress", {"label": "Indexing repository", "value": 0.42})
emit_ui("metric", {"label": "tokens used", "value": 12840, "unit": "tok"})
emit_ui("agent_card", {"name": "reviewer", "provider": "claude_code", "status": "working"})
```

## L2 构造（第二阶段）

AG-UI 入口还提供**L2 构造**——把原始事件流折叠成结构化视图的高层投影。作为 agent 你不用自己写
L2 构造，但要知道它们存在，因为你的 `emit_ui` 意图会喂给它们：

- **`SupervisorDashboardStream`**——把 `STATE_SNAPSHOT`/`STATE_DELTA` 加上你的 `agent_card`
  发件折叠成实时集群层级视图。
- **`MultiAgentSessionTimeline`**——从 `TOOL_CALL` 生命周期事件重建委派与消息时间线。
- **`AgentHandoffWithApproval`**——完整的打断生命周期：provider 提问 → 原因归类 →
  打断 → 批准/驳回/编辑 → 投递。
- **`CrossProviderStateSync`**——跨 provider 的一致性证明。

**运行面**（`POST /agui/v1/run`）以标准 AG-UI 帧返回运行生命周期和审批打断；实时构造帧在
`GET /agui/v1/stream` 上。打断（审批提示）走 `POST /agui/v1/interrupts/{id}/resume` 恢复。

细节见：[references/l2-constructs.md](references/l2-constructs.md) 和
[references/run-plane.md](references/run-plane.md)。

## 坑点

1. **往未开启的入口发件**——`MUSELOOP_AGUI_ENABLED` 没设时，`emit_ui` 会返回 `{"ok": false}`
   而不报错。别把它当成错误去重试——这是设计上的空操作。做法：返回里永远检查 `ok`，
   但不要因为它失败。

2. **超过 8 KB 的 props 会被拒绝**——工具抛出 `ValueError`，不会有任何渲染。做法：引用文件
   路径，不要把内容嵌进去。props 只放元数据（路径、数量、标签）。

3. **没有 HTML 出口**——props 里的字符串按纯文本渲染。试图通过 props 夹带标记（例如
   `<script>`、`<iframe>`）不会生效，看起来还像坏了。做法：用结构化 props，不用标记。

4. **每个有意义的时刻只发一个意图**——每个 token 或每次工具调用都发 `progress` 卡片会把流
   冲垮，客户端渲染也随之变差。做法：在里程碑处发（开始、25%、50%、75%、完成），或者每个
   逻辑阶段发一次。

5. **`approval_card` 目前只负责展示**——它给操作者在仪表盘里提供了批准/驳回的入口，但动作会
   路由到仪表盘自己的命令通道，不会回到你这里。做法：配合你所用 provider 自己的等待输入
   机制（例如 Kiro 的信任提示、Claude Code 的权限对话框）。

6. **白名单外的组件会在服务端被拒绝**——白名单是固定的（`approval_card`、`choice_prompt`、
   `diff_summary`、`progress`、`metric`、`agent_card`）。写错名字或用了新名字会返回 HTTP 400。
   做法：只用这六个名字，注意拼写。

## 本地验证

```bash
# 1. Server with the surface on
MUSELOOP_AGUI_ENABLED=true uv run museloop-server

# 2. Watch the stream (SSE frames print as they arrive)
curl -N 'http://localhost:9889/agui/v1/stream'

# 3. Emit from anywhere (the MCP tool does exactly this)
curl -sX POST http://localhost:9889/agui/v1/emit_ui \
  -H 'Content-Type: application/json' \
  -d '{"component":"progress","props":{"label":"demo","value":0.5}}'
```

流上会出现一个 `data:` 帧，`"type":"CUSTOM"`、`"name":"museloop.generative_ui"`，你的组件和
props 放在 `value` 里；白名单外的组件会以 HTTP 400 被拒绝。

## 相关文档

- `examples/ag-ui/ag-ui-dashboard/`——一个可运行的演示（`run.sh` + `showcase.sh`），会把六个
  组件全部跑一遍，并演示白名单外组件被拒绝。
- `docs/agui.md`——AG-UI 流与生成式界面的参考文档。
- **`museloop-mcp-apps` 技能**——操作和扩展 MCP Apps 入口，让你的 `emit_ui` 意图在宿主仪表盘
  （Claude Desktop、VS Code 等）里渲染。
- **`mcp-apps-builder` 技能**——构建消费 AG-UI 流的新 MCP App 视图，你发出的意图会流入其中。
