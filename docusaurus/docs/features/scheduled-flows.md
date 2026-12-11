---
sidebar_position: 4
---

# 定时流程

流程让你用 cron 表达式把智能体会话排成自动运行。流程是带 YAML frontmatter 的 Markdown 文件，里面指定何时运行、用哪个智能体 profile，以及可选的、用于条件执行的闸门脚本（gating script）。

## 前置条件

- 定时执行要求 `museloop-server` 正在运行。
- 流程里引用的智能体 profile 必须已安装。

## 快速开始

```bash
# 1. 启动 museloop server
museloop-server

# 2. 添加流程
museloop schedule add daily-standup.md

# 3. 列出流程，查看排期与状态
museloop schedule list

# 4. 手动触发流程（忽略排期；闸门脚本仍会运行）
museloop schedule run daily-standup

# 5. 查看正在运行的会话（流程使用 museloop-flow- 前缀）
museloop session list
museloop session status museloop-flow-daily-standup
```

## 流程文件格式

流程文件是带 YAML frontmatter 的 Markdown，frontmatter 里放排期元数据。Markdown 正文是发给智能体的提示词。

### 简单的定时任务

**`daily-standup.md`**
```markdown
---
name: daily-standup
schedule: "0 9 * * mon-fri"
agent_profile: developer
provider: kiro_cli
---

Review yesterday's commits and create a standup summary.
```

调度器（APScheduler）把星期计数从周一开始算作 `0`，所以星期几要写名字（`mon-fri`），因为写数字 `1-5` 会在周二到周六运行。

### Frontmatter 字段

| 字段 | 必填 | 说明 |
|-------|----------|-------------|
| `name` | 是 | 流程的唯一标识 |
| `schedule` | 是 | cron 表达式（5 段：分 时 日 月 周） |
| `agent_profile` | 是 | 要启动的智能体 profile |
| `provider` | 否 | 覆盖 provider（默认 `kiro_cli`） |
| `script` | 否 | 用于条件执行的闸门脚本路径 |

## 用闸门脚本做条件执行

闸门脚本在运行时决定流程是否执行。脚本必须输出 JSON，含一个布尔值 `execute` 和一个 `output` 对象，`output` 的键会成为提示词里的模板变量。两个键都必填——缺任一个都会让流程失败。

**`monitor-service.md`**
```markdown
---
name: monitor-service
schedule: "*/5 * * * *"
agent_profile: developer
script: ./health-check.sh
---

The service at [[url]] is down (status: [[status_code]]).
Please investigate and triage the issue.
```

**`health-check.sh`**
```bash
#!/bin/bash
URL="https://api.example.com/health"
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$URL")

if [ "$STATUS" != "200" ]; then
  echo "{\"execute\": true, \"output\": {\"url\": \"$URL\", \"status_code\": \"$STATUS\"}}"
else
  echo "{\"execute\": false, \"output\": {}}"
fi
```

`execute` 为 `false` 时，这一拍跳过该流程。提示词正文里的模板变量（`[[key]]`）会用 `output` 对象里的值替换；`[[key]]` 找不到对应条目会报错并中止流程。

## 流程命令

```bash
# 从文件添加流程
museloop schedule add daily-standup.md

# 列出所有流程（排期、下次运行、启用状态）
museloop schedule list

# 启用被禁用的流程
museloop schedule enable daily-standup

# 禁用流程（保持注册但跳过执行）
museloop schedule disable daily-standup

# 手动运行流程（忽略排期；闸门脚本仍会运行）
museloop schedule run daily-standup

# 彻底移除流程
museloop schedule remove daily-standup
```

## 调度是怎么跑的

1. `museloop-server` 跑一个后台调度器，每分钟评估一次已注册的流程。
2. 当流程的 cron 表达式匹配当前时间、且流程处于启用状态时：
   - 若定义了 `script`，就先执行它。只有输出里含 `"execute": true`，流程才继续。
   - 用指定的 `agent_profile` 与 `provider` 启动一个新的 museloop 会话。
   - 把提示词（其中的模板变量已解析）发给智能体。
3. 产生的会话在 herdr-core 终端里运行，可以在 Web 界面里看实时输出，或用 `museloop shutdown` 关掉。

## 示例：早晨冷知识

```markdown
---
name: morning-trivia
schedule: "30 7 * * *"
agent_profile: developer
---

Tell me an interesting fact about world history. Keep it to one paragraph.
```

```bash
museloop schedule add ./flows/morning-trivia.md
museloop schedule list
```
