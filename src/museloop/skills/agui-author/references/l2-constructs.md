# AG-UI L2 构造库参考

L2 构造是把原始 AG-UI 事件流折叠成结构化、可查询视图的高层投影。它们位于
`services/agui/`，都继承自 `AguiConstruct`。

## 架构

```
Raw events (L1 stream) → L2 constructs (fold/project) → Dashboard views
                                                       → Run plane frames
                                                       → Interrupt lifecycle
```

所有构造都有这些性质：
- 只用一条读/写接缝（不做直接 I/O）
- 采用 apply-else-drop 的错误隔离（坏事件不会让折叠崩溃）
- 通过 `BoundedSeen` 去重（上限 1 万，超出时淘汰最旧的一半）
- 保护隐私：只带元数据，绝不带消息正文

## SupervisorDashboardStream

**用途：** 把 `STATE_SNAPSHOT` 和 `STATE_DELTA` 事件折叠成实时集群层级视图，
包含监督者与 worker 的关系和滚动状态。

**消费的事件：**
- `STATE_SNAPSHOT`——某个时间点的完整集群状态
- `STATE_DELTA`——增量更新（终态变更、新终端）

**与 agent 的交互：** 你发出的 `agent_card` 会喂给这个构造。发出带自己 name、provider、
status 的 `agent_card`，你就会出现在仪表盘的层级视图里。

**示例：** `examples/ag-ui/ag-ui-supervisor-dashboard/`

## MultiAgentSessionTimeline

**用途：** 从完整的 `TOOL_CALL_START` → `TOOL_CALL_END` 生命周期重建委派与消息时间线。

**消费的事件：**
- `TOOL_CALL_START`——某个编排工具被调用（handoff、assign、send_message）
- `TOOL_CALL_END` / `TOOL_CALL_RESULT`——该工具执行完毕

**与 agent 的交互：** 你每次执行 `handoff` 或 `assign` 都会生成时间线条目。时间线展示
委派链、并行工作和消息流向。

**示例：** `examples/ag-ui/ag-ui-session-timeline/`

## AgentHandoffWithApproval

**用途：** 审批提示的完整人在环打断生命周期。

**流程：**
1. Provider 进入 `WAITING_USER_ANSWER` 状态（信任提示、权限对话框）
2. `ApprovalBridge` 检测到该状态并创建打断
3. 原因被归类（`claude-code:permission_request`、`kiro:trust_prompt` 等）
4. 一张 `approval_card` 被发到 AG-UI 流上
5. 操作者通过 REST 或运行面恢复来批准/驳回/编辑
6. 决定被投递到终端（通过 tmux 发送按键）

**恢复入口：**
- REST：`POST /agui/v1/interrupts/{id}/resume`，请求体为 `{"decision": "approve"|"deny"|"edit", "edited_text": "..."}`
- 运行面：`POST /agui/v1/run` 的 SSE 流里的 `resume[]` 映射
- `claude-code:permission_request` 只提供批准和驳回；对它做 `edit` 决定会被拒绝（REST 上 422，运行面上 `RUN_ERROR`），而且发生在任何输入之前，打断仍保持待处理状态。如果同一个打断的批准或驳回投递已经在路上，后来的 `edit` 会并入那次投递并返回该决定的结果，其中会写明实际投递的决定；`edit` 本身不会被输入。

**并发模型（PR #485 加固）：**
- 每个打断一个投递任务（`_deliver_and_commit`），屏蔽取消
- 每终端一把锁，防止多个打断之间按键交错
- 投递失败 → `DeliveryError` → REST 502 `{retryable: true}` / 运行面 `RUN_ERROR`
- 幂等的重复恢复会并入已有的投递任务

**示例：** `examples/ag-ui/ag-ui-handoff-approval/`

## CrossProviderStateSync

**用途：** 一致性证明：把跨多个 provider 的快照与增量流折叠起来，得到的状态与
`build_dashboard_snapshot` 深度相等。

**已验证的 provider：** `kiro_cli`、`claude_code`、`codex`

**与 agent 的交互：** 透明——保证你的 `emit_ui` 意图无论跑在哪个 provider 上都渲染一致。

**示例：** `examples/ag-ui/ag-ui-cross-provider-sync/`

## agent 常用模式

### 向仪表盘投送数据
```python
# Make yourself visible in the fleet view
emit_ui("agent_card", {"name": "reviewer", "provider": "kiro_cli", "status": "reviewing"})

# Update your status as work progresses
emit_ui("agent_card", {"name": "reviewer", "provider": "kiro_cli", "status": "complete"})
```

### 向时间线投送数据
编排工具调用（`handoff`、`assign`、`send_message`）会自动生成时间线条目，不需要显式调用
`emit_ui`。

### 处理审批
如果你的动作触发了审批提示（例如破坏性操作），发一张 `approval_card` 给操作者补充上下文：
```python
emit_ui("approval_card", {
    "title": "Delete production table?",
    "detail": "DROP TABLE users (142,000 rows)",
    "risk": "high"
})
```
审批生命周期由 `AgentHandoffWithApproval` 处理——你只管发卡片补充上下文。
