# 临时 agent（Ephemeral agents）

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

## 现有内容

服务器创建有界的、归创建者所有的临时 profile。它们的生命周期是
**创建（create）**、**认领（claim）**、**启动（launch）**、**释放（release）**、周期性 **清扫（sweep）**，以及一个
创建与后续事件的 **归档（archive）**。启动使用 `assign` 或 `handoff`。默认情况下，被记录为正在运行的 YAML 或脚本工作流步骤的
创建者会被拒绝；参见
[Ephemeral agents](../ephemeral-agents.md) 了解生命周期与操作员设置。

## 用户如何触达它

museloop MCP server 中的 `create_ephemeral_agent`，或 `POST /ephemeral-agents`，会创建一个
名字；`POST /ephemeral-agents/{name}/claim` 认领它。创建者用
`assign` 或 `handoff` 启动它。操作员设置 `ephemeral.allow_runtime_in_workflows`
默认为 false。

## 如何驱动它

要做一次实况驱动（live drive），在一个自有 `MUSELOOP_HOME_DIR` 的端口 19889 上启动一个 **scratch** museloop server，
在该 home 的 `settings.json` 中把 `ephemeral.enabled` 设为 JSON `true`，并使用一个能调用 museloop MCP 工具的已认证 provider：

```bash
export MUSELOOP_HOME_DIR="$(mktemp -d)" MUSELOOP_API_PORT=19889
museloop init
# Set ephemeral.enabled to true in this scratch home's settings.json.
museloop-server --port 19889
```

在另一个使用相同 scratch `MUSELOOP_HOME_DIR` 和 `MUSELOOP_API_PORT` 的终端中，
创建一个脚本工作流，其步骤调用该 MCP 工具（操作员必须在运行前批准
该工作流计划；参见
[workflow approval](../workflows.md#plan-approval-script-tier)）：

```python
from museloop_workflow import emit_output, run_step

result = run_step(
    "claude_code", "developer",
    "Call create_ephemeral_agent with purpose 'check', brief 'Check only', "
    "and tools ['fs_read']. Report its refusal rule only.",
)
emit_output({"result": result.output})
```

把这份草稿保存为 `ephemeral-check.py`，然后运行：

```bash
museloop workflow create ephemeral-check --from-file ./ephemeral-check.py
museloop workflow run ephemeral-check
```

该步骤的 MCP 结果为 `{success: false, rule:
"runtime_ephemeral_disabled_in_workflows"}`；用该步骤的 `caller_id` 直接发
`POST /ephemeral-agents` 会返回 HTTP 400，规则相同。设置了
`allow_runtime_in_workflows: true` 的操作员则允许该创建，归档会记录
`runtime_unapproved: true` 以及两个 ID。

**此处未验证实况驱动：** `mock_cli` 会打印 prompt 但不调用 MCP
工具，而这个隔离检查没有已认证的交互式 provider。下面的测试不会启动任何
实况 server 或 provider。它们使用假终端、生产步骤记录器，以及一个
模拟的 HTTP/MCP 中继。

在仓库根目录下，用 `uv sync` 安装测试依赖，然后用仓库常规的 pytest 工具运行
这个隔离检查：

```bash
uv run pytest --no-cov -q test/services/test_ephemeral_workflow_boundary.py test/mcp_server/test_create_ephemeral_agent.py
```

该隔离检查使用全新的测试 HOME 和 MUSELOOP_HOME_DIR 通过：

```text
89 passed, 7 warnings in 8.01s
```

## 通常有哪些假象

- **症状：** 被委派的子级即便在默认情况下也能创建。**原因：** 只把
  它自己的终端 ID 与实况运行注册表进行核对，而未核对继承的环境
  标记（`src/museloop/services/script_runner.py:611`）。**修复：**
  使用其记录的工具 allowlist 来限制委派；不要依赖该检测器
  来约束子级。
- **症状：** 某个步骤终端可能在其运行已经收敛或消失之后创建。
  **原因：** 只有仍在注册表中的运行中运行和运行中步骤才会匹配
  （`src/museloop/services/script_runner.py:615`）。**修复：** 把此
  检查视为建议性的，而非授权边界，并保持该功能关闭，
  除非操作员接受所记录的局限性
  （`src/museloop/services/ephemeral_service.py:775`；
  [操作员设置](../ephemeral-agents.md#operator-settings)）。
- **症状：** 一个超时的 YAML 步骤 worker 可能在稍后一次重试期间创建。
  **原因：** 完成超时会让那个 worker 保持存活；下一次尝试会替换
  它记录的终端 ID（默认重试三次），因此较早的 worker 不再被匹配。
  **修复：** 单独拆除超时的 worker；把该拒绝视为建议性的
  （[限制](../ephemeral-agents.md#operator-settings)）。
