# 流程（Flows）— 定时智能体会话

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

流程（Flows）让你用 cron 表达式定时自动运行智能体会话。

> **命令更名：** 命令现为 `museloop schedule`（[#378](https://github.com/musey168/museloop/issues/378)）。`museloop flow` 仍作为已弃用的别名可用，会向 stderr 打印一条警告，未来版本将移除。请把脚本和 cron 条目更新为 `museloop schedule`。其余不变——流程文件、`~/.museloop/flows` 以及已存储的调度都不受影响。

## 前置条件

先安装你想使用的智能体配置（agent profile）：

```bash
museloop install developer
```

## 快速开始

下面的示例流程每天早上 7:30 提一个简单的世界常识问题。

```bash
# 1. Start the museloop server
museloop-server

# 2. In another terminal, add a flow
museloop schedule add examples/flow/morning-trivia.md

# 3. List flows to see schedule and status
museloop schedule list

# 4. Manually run a flow (optional - for testing)
museloop schedule run morning-trivia

# 5. View flow execution (after it runs)
tmux list-sessions
tmux attach -t <session-name>

# 6. Cleanup session when done
museloop shutdown --session <session-name>
```

> **重要：** 要让流程按调度执行，`museloop-server` 必须处于运行状态。

## 示例 1：简单的定时任务

一个按固定间隔、使用静态提示词运行的流程（无需脚本）。

**文件：`daily-standup.md`**

```yaml
---
name: daily-standup
schedule: "0 9 * * mon-fri"  # 9am weekdays
agent_profile: developer
provider: kiro_cli  # Optional, defaults to kiro_cli
engine: v2          # Optional Kiro engine; v2 is the default, v3 (alias kas) is not launchable yet
---

Review yesterday's commits and create a standup summary.
```

调度器（APScheduler）把星期一作为一周的第 `0` 天，因此星期需写成名称（`mon-fri`），因为数字 `1-5` 表示的是周二到周六。

## 示例 2：带健康检查的条件执行

一个监控服务、仅在出问题时才执行的流程。

**文件：`monitor-service.md`**

```yaml
---
name: monitor-service
schedule: "*/5 * * * *"  # Every 5 minutes
agent_profile: developer
script: ./health-check.sh
---

The service at [[url]] is down (status: [[status_code]]).
Please investigate and triage the issue:
1. Check recent deployments
2. Review error logs
3. Identify root cause
4. Suggest remediation steps
```

**脚本：`health-check.sh`**

```bash
#!/bin/bash
URL="https://api.example.com/health"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$URL")

if [ "$STATUS" != "200" ]; then
  # Service is down - execute flow
  echo "{\"execute\": true, \"output\": {\"url\": \"$URL\", \"status_code\": \"$STATUS\"}}"
else
  # Service is healthy - skip execution
  echo "{\"execute\": false, \"output\": {}}"
fi
```

## 流程命令

```bash
# Add a flow
museloop schedule add daily-standup.md

# List all flows (shows schedule, next run time, enabled status)
museloop schedule list

# Enable/disable a flow
museloop schedule enable daily-standup
museloop schedule disable daily-standup

# Manually run a flow (ignores schedule)
museloop schedule run daily-standup

# Remove a flow
museloop schedule remove daily-standup
```

## 通过 API 管理流程

`museloop-server` 提供了校验、创建、编辑流程的路由，因此你不必自己编写流程文件。[API 概览](api.md#流程)列出了每条流程路由及其作用域。以下三条是编写类路由。

**校验定义。** `POST /flows/validate` 校验一个定义且不写入任何内容。它接收 `name`、`schedule`、`agent_profile`、`provider`（默认 `kiro_cli`）和 `prompt_template`，需要 read、write 或 admin 作用域。

```bash
curl -s -X POST http://localhost:9889/flows/validate \
  -H 'Content-Type: application/json' \
  -d '{"name": "daily-standup", "schedule": "0 9 * * mon-fri", "agent_profile": "developer", "prompt_template": "Summarize yesterday."}'
```

`prompt_template` 为必填项，且必须是字符串（空字符串可以），与 `POST /flows` 相同。

对任何 JSON 对象（无论其值为何），回答都是 `200`：

```json
{"valid": true, "errors": [], "next_runs": ["2026-11-23T09:00:00-08:00", "2026-11-24T09:00:00-08:00", "2026-11-25T09:00:00-08:00"]}
```

- `errors` 为每个校验失败的字段保存一条 `{field, message}` 记录：名称不在 `^[A-Za-z0-9_-]{1,64}$` 范围内、调度器拒绝的调度、超过 256 字符的调度、在 41 年内都不会触发的调度（`this schedule never fires`）、`schedule`/`agent_profile`/`provider` 中含控制字符、`agent_profile` 或 `provider` 为空或非字符串，或名称已被某个已注册流程占用。
- `next_runs` 保存由调度器计算的下三次触发时间，采用服务器本地时区。当调度有错误时为空。
- 若 `TZ` 不是 zoneinfo 名称（例如 `AEST-10`，或没有 zone 文件的 `EST5EDT`），服务器会记录一条警告，并按当前 UTC 偏移显示触发时间、不含夏令时规则，因此下一次时钟变更之后的触发时间会显示为今天的偏移。流程仍按存储的本地墙钟时间运行。请在 `TZ` 中设置诸如 `Australia/Sydney` 的 zoneinfo 名称，以便每个日期都显示正确的偏移。
- 该路由从不写文件或行，不接受 `script` 字段，也不检查路径。

**创建流程。** `POST /flows` 接收相同字段，外加一个可选的 `enabled` 布尔值（默认 `true`）。发送 `"enabled": false` 可注册流程而不武装它，之后用 `POST /flows/{name}/enable` 或 `museloop schedule enable` 启用。

**编辑流程。** `PUT /flows/{name}` 修改 `schedule`、`agent_profile`、`provider` 和 `prompt_template`。每项都是可选的，你省略的字段会保留其存储值。

```bash
curl -s -X PUT http://localhost:9889/flows/daily-standup \
  -H 'Content-Type: application/json' \
  -d '{"schedule": "30 8 * * mon-fri"}'
```

- 服务器把你的字段合并到已存储的流程之上，用与 validate 相同的规则校验结果，并通过临时文件加重命名的方式重写流程文件。
- 它只编辑你发送的 front-matter 键，因此 `script`、`engine` 以及任何其他键保持原样。服务器会重新序列化整个文件，因此 front matter 内的注释不会被保留。
- 已启用的流程会获得新的 `next_run`。已禁用的流程保持禁用，并保留其存储的 `next_run`。
- 若流程文件不在 `$MUSELOOP_HOME_DIR/flows`（默认 `~/.aws/museloop/flows`）下，或已不存在，服务器返回 `409` 且不触碰该文件。这包括用 `museloop schedule add ~/.museloop/flows/<file>.md` 添加的流程。要通过 API 编辑这类流程，请把其文件移入 `$MUSELOOP_HOME_DIR/flows`，然后运行 `museloop schedule remove <name>` 与 `museloop schedule add <new path>`。remove 只删除注册，重新添加流程会将其启用。你也可以手动编辑该文件。
- 请求体只接受这四个字段。任何其他字段（包括 `script`）都返回 `422`。
- 它需要 write 或 admin 作用域。

### 对现有调用方的变更

这些变更影响 `POST /flows` 与 `museloop schedule add`。带有有效定义的请求行为与之前一致。

- **错误定义返回 422 且不写入任何内容。** 此前，调度器拒绝的调度会在流程文件已写入之后返回 `404`。现在路由先做校验，返回 `422` 并附带 `{"detail": {"errors": [{"field": "...", "message": "..."}]}}`，且不会创建任何文件。
- **422 响应体不止一种形状。** 解析失败的请求体（缺少字段、类型错误、`name` 含 `/`、`\` 或 `..`、`schedule`/`agent_profile`/`provider` 中含控制字符，或 `agent_profile`/`provider` 为空）保留 FastAPI 的形状：`detail` 是 `{loc, msg, type}` 条目组成的列表。能解析但校验失败的定义使用 `detail.errors`。服务器注册文件时出现的其他任何 `ValueError` 会返回 `422`，`detail` 为消息字符串（此前是 `404`）。读取之前请先判断 `detail` 是列表、对象还是字符串。
- **已注册的名称返回 409。** 此前路由会覆盖已存在的流程文件然后返回 `500`。现在它返回 `409`，文件与行保持不变。当新流程的文件正是另一个流程注册所用的文件时，也会返回 `409`。定义错误优先：名称被占用但调度也错误时返回 `422`。
- **`enabled` 为新增且可选。** 省略它的调用方仍会创建已启用的流程。
- **`museloop schedule add` 应用相同的检查。** 它还会拒绝空的 `agent_profile` 或 `provider`、`schedule`/`agent_profile`/`provider` 中的控制字符，以及非字符串的值（例如未加引号的数字作为名称）。名称或调度错误的消息开头文本与之前相同。

## 工作流调度示例

[`examples/workflows/pr-health/`](../examples/workflows/pr-health/) 将一个
参数化的 Python 工作流与一个定时流程结合。其每周 cron 条目使用
一个确定性守卫，以在跨月边界时产生精确的 14 天节奏。定时运行默认
为非变更的 dry-run 模式。它单独注册的 apply 模板只授权评论；该工作流
不能更改标签、PR 状态、评审、状态或检查。

注册该 apply 模板并非授权边界——流程提示词已明确说明这一点。由于一次运行的
`inputs` 是计划标识符的一部分，`mode=apply` 与 `mode=dry_run` 是不同的计划，
因此一旦启用 `workflow.require_approval`，它就需要自己的
`museloop workflow approve <plan_id>`。该示例还约束了自身的噪音：通知按 epoch
分组，带 90 天再进入冷却与生命周期上限，因此一个长期陈旧的 PR 只会收到
少量固定的评论，而不是每次运行就有一条、永远如此。
