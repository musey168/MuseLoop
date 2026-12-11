# 启动决策

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

当调用方不指定模型时，museloop 会通过 `model.route` 把普通委派路由到已安装的
profile。本地与远程 assign、弹性 assign、handoff 和 CLI handoff 都用这一套。每一个决策点
（见[决策点与状态](#决策点与状态)）**默认关闭**，所以在操作员启用路由之前，普通启动
会保持既有行为。

只有当临时 agent 的 spec 设了 `model_tier: "auto"` 时才会被路由；见
[临时 agent](ephemeral-agents.md#模型档位-auto)。普通终端创建，以及不发原始任务消息的
旧客户端，都不会被路由。空的任务消息同样不会被路由：本地与远程 assign、弹性 assign、
handoff 和 CLI handoff 会以未路由的方式启动它，而不是拒绝它，和完全不发消息时一样。
CLI 仍然会在启动任何东西之前拒绝空的 `--message-file`。复用终端和重放工作流步骤不会启动
任何东西，所以两者都不会跑决策。脚本工作流自己的那一步不在 decider 的范围内；在 shadow
或 on 模式下它会得到一条 `out_of_scope` 记录。从那一步内部发出的 agent assign 或 handoff
仍然是普通委派。

## 决策点与状态

| 决策点 | 有序选项 | 用途 |
| --- | --- | --- |
| `model.route` | `small`、`medium`、`large` | 选择模型规模 |
| `effort.route` | `low`、`medium`、`high` | 为临时 `effort: "auto"` spec 选择推理强度 |
| `provider.route` | museloop provider ID，每次启动时收窄 | 为临时 `provider: "auto"` spec 选择 CLI |
| `task.long_context`、`task.deep_reasoning`、`task.read_only`、`task.needs_network` | `yes`、`no` | 描述一个临时任务，让 museloop 能把它匹配到模型；一个开关 `task.features` 把这四个全部关掉，或切到 shadow 或 on（见[把 helper 匹配到模型](#把-helper-匹配到模型)） |

每个决策点还接受 `unsure`。`off` 不问任何东西，也不写记录。`shadow` 记录 decider 本会
选什么，但不等待它，也不改变启动所用的模型。`on` 会等到配置的超时，然后使用一个有信心
的答案或一个确定性的兜底。调用方显式给的值会跳过 decider。已安装 profile 的模型是兜底，
在 on 模式下可能被覆盖。

`provider.route` 没有顺序、上限、下限或默认值。museloop 为每次启动计算它的选项，总是
包含兜底，并把它们作为请求的 `options` 发出，同时把 `facts.provider` 设为兜底。落在它们
之外的答案 —— 哪怕是另一个已知的 provider ID —— 都会以 `invalid_answer` 兜底。只有一个
选项的启动不问任何东西，并记录 `single_option`。它的兜底是创建者的 provider
（`fallback_source: creator`）。它在同一次启动的任何其他决策点之前被问，而这次启动的
每一次问都共享一个请求和一个 `request_id`；后面的决策点能从 `facts.provider` 看到它解析
到的 provider、它的层级表，以及它是否遵守模型和强度。

兜底顺序是：已安装 profile 的默认、策略默认、然后 provider 默认。必需的策略层级必须能
映射到模型，否则启动被拒绝。策略检查在作用域检查和 decider 调用之前运行。高于策略上限
的显式值会被拒绝；高于上限的 decider 答案会被封顶。策略还可以带一个模型层级下限或一个
强度下限。低于它的显式值会被拒绝，低于它的 decider 答案会被抬到下限并记录为 `capped`。
一个下限需要一个处于它或之上的默认，且不得超过上限。同时有层级下限和上限时，从下限到
上限的每一个层级都必须被映射。启动时的策略检查覆盖信封中每一个被检查的 provider，包括
目标之外的 provider。那个集合里任何一处缺失的映射都会拒绝启动，并指明
`model_tiers.<provider>.<tier>`。

## 委派结果

on 模式下一次合资格的委派会在 assign、handoff 或弹性 assign 的工具结果里加一条注记。
CLI handoff 在用 `--no-wait` 提前返回时，以及在等待它刚创建的终端时，都会带上它。

| 结果 | 注记示例 |
| --- | --- |
| 已应用 | `ran on model-small (auto: small 0.91)` |
| 被策略封顶 | `ran on model-medium (auto: large 0.91, capped to medium)` |
| 兜底 | `ran on model-default (auto: fallback, unsure)` |
| 模型无法背书 | `ran on provider default (auto: fallback, not_honored)` |
| 匹配后层级被抬高 | `ran on claude-opus-5-5 (auto: medium 0.90, matched long_context -> large)` |
| 匹配到另一个 CLI | `ran on gpt-5.5-pro (auto: medium 0.90, matched long_context+read_only -> codex large)` |
| 在 decider 的规模上匹配 | `ran on gpt-5.5 (auto: medium 0.90, matched read_only)` |
| 加了网络提示 | `...; the task may need network access, and this helper has no web_fetch` |

只有当匹配改变了什么时，注记才带箭头：层级抬高时是 ` -> <tier>`，helper 换到另一个 CLI
时是 ` -> <cli> <tier>`。在同一个 CLI 上以 decider 的规模就覆盖掉的需求，只会加上
`, matched <needs>`。

注记来自这次启动的 `model.route` 记录，所以它需要 `model.route` 处于 on。当
`provider.route` 绑定到 `match` 而 `model.route` 关闭、处于 shadow 或被给了显式层级时，
一个把 helper 换到另一个 CLI 的匹配不会加注记：创建者不会被告知这次调动。helper 的
`provider.route` 记录会显示它（`outcome` 为 `applied`，`match_pick`）。

只有当绑定的终端记录了某个模型、并且 provider 遵守它时，注记才会点名模型。否则它说
`provider default`。兜底原因是固定值，包括 timeout、error、unsure 和未映射的层级。
普通委派没有策略信封，所以封顶只留给提供了信封的调用方。

server 把这条注记放在可选的 `X-museloop-Decision` 响应头里，不放在响应体里。模型 ID
字母表之外的字符会被百分号编码一次，包括空格、非 ASCII 和控制字符。客户端原样显示这个
头，不做解码。构建响应头时的错误不会让一个已经成功的启动失败。

关闭、shadow、显式模型的调用、被排除的 profile 和旧客户端都不会显示注记。被拒绝的启动
返回错误。终端创建的幂等重试不启动任何东西，也不显示注记。终端和兄弟响应不会新增任何
决策字段。

一个已决策的 Kiro 模型如果没通过能力探测，会用「没有路由时本会使用」的那个模型重试。
那个兜底在任何分配之前被探测，记作 `fallback` / `not_honored`，并反映在注记里。
一个不支持的显式模型仍然返回既有的错误。

## 设置

除 shadow 的限制 `shadow.max_concurrent` 和 `shadow.max_pending` 之外，设置每次调用都会
重新读取，前者由 server 在启动时读一次。决策点状态的优先级是：

1. server 环境里的 `MUSELOOP_DECISION_MODEL_ROUTE`、`MUSELOOP_DECISION_EFFORT_ROUTE`、
   `MUSELOOP_DECISION_PROVIDER_ROUTE` 和 `MUSELOOP_DECISION_TASK_FEATURES`。可重复传的
   `museloop-server --decision model.route=shadow` 参数为该 server 进程设置对应的变量，
   替换掉继承来的值。
2. `settings.json` 里的 `decisions.points.<point>.state`。
3. `off`。

`--decision` 在启动时拒绝未知的决策点或状态。变量或 `settings.json` 里的非法状态意味着
那一层是关闭的；它不会向下穿透。设置文件读不出来时，每个决策点都关闭。
`museloop decisions status` 描述的是 CLI 的环境，看不到正在运行的 server 的参数；server
会在启动时以及这些设置变化时记录它的生效设置（见[诊断](#诊断)）。

server 在启动时捕获这些覆盖项，并一直保留到重启。只要有覆盖项存在，
`museloop decisions set <point> off` 和 `decisions_set_point` 只改 `settings.json`：
正在运行的 server 仍然对该决策点使用覆盖值。`museloop decisions off` 会把正在运行的
server 上每个决策点都关掉，包含覆盖项：它的停止标记在参数层和环境层之上被检查
（见 External deciders）。

```json
{
  "decisions": {
    "points": {
      "model.route": {"state": "off", "decider": "fixed_table", "exclude_profiles": []},
      "effort.route": {"state": "off", "decider": "fixed_table"}
    },
    "on_timeout_ms": 1000,
    "confidence_threshold": 0.7,
    "retention_days": 90,
    "shadow": {"max_concurrent": 4, "max_pending": 64, "timeout_ms": 10000},
    "deciders": {
      "fixed_table": {
        "model.route": {"profiles": {"developer": "small"}, "roles": {"reviewer": "medium"}}
      }
    }
  },
  "model_tiers": {
    "codex": {"small": "model-small", "medium": "model-medium", "large": "model-large"}
  }
}
```

`model_tiers` 在顶层，这样显式 spec 的层级在所有决策都关闭时也能用它。键是 museloop
provider ID，选项是三个模型层级，值是模型 ID。非法映射会被忽略并给出警告。没有表的
provider 不会被配置校验检查，除非它在 `allowed_providers` 里被列出；启动时的检查仍然会
因为目标上一个未映射的必需默认而拒绝启动。

`exclude_profiles` 把已安装的 profile 钉在它们既有的模型解析上：对于通过了策略的启动，
既不提问 `model.route`，也不产生 `model.route` 记录。它不改变任何其他决策点；这个版本
里没有任何已安装的启动会问 `effort.route`。被拒绝的启动在 shadow 或 on 模式下仍然会写
一条 rejected 记录。未安装的名字会被保留但不起作用。决策没有 profile frontmatter 开关。

`museloop decisions tune` 接受 50–5000 毫秒的 on 超时、0–1 的阈值和 1–36500 天的保留期，
其他值一律拒绝。保留期为 `0` 会被拒绝；它不表示无限制。`settings.json` 里、或标量覆盖项
`MUSELOOP_DECISION_ON_TIMEOUT_MS` 和 `MUSELOOP_DECISION_CONFIDENCE_THRESHOLD` 里超出这些
范围的值会被夹取，并给出警告。固定表先查 profile，再查角色，查不到就不给答案。它是一个
decider，永远不是兜底解析的一部分。一个声明了临时 `effort: "auto"` 的启动也按这种方式
读 `effort.route` 表，但它的请求不带 profile 或 role 事实，所以以 profile 或 role 为键的
条目永远匹配不上它；其他任何启动都不会读这些条目。`provider.route` 的条目同理：只有
声明了临时的启动会问那个决策点，所以为它准备的表条目永远匹配不上，表会记录 `no_answer`。
shadow 默认是四个并发、64 个待处理任务，decider 超时 10000 毫秒。这些没有 CLI 设置项；
`settings.json` 里的值会被夹取（并给出警告）到 1–1024 并发、0–100000 待处理和
50–60000 毫秒。溢出记作 `shadow_dropped`；关停和崩溃恢复会把未完成的决策标记为
interrupted。

## 操作员控制

```bash
museloop decisions status
museloop decisions off
museloop decisions enable <name>
museloop decisions disable <name>
museloop decisions show <name>
museloop decisions set model.route shadow --decider fixed_table
museloop decisions tier codex small model-small
museloop decisions tier codex large --unset
museloop decisions table model.route --profile developer small
museloop decisions table effort.route --role developer medium
museloop decisions exclude --add reviewer
museloop decisions exclude --remove reviewer
museloop decisions tune --on-timeout-ms 1000 --threshold 0.7 --retention-days 90
museloop decisions list --point model.route --since 2026-01-01 --limit 100
museloop decisions purge --before 2026-01-01
museloop decisions purge --all --rotate-key
museloop decisions set task.features shadow --decider <name>
museloop decisions set provider.route on --decider match
museloop decisions match show [--json]
museloop decisions match check
museloop decisions match explain --needs long_context --size medium --tier-auto --fallback claude_code
```

运维用的 stdio MCP server 提供 `decisions_status`、`decisions_off`、
`decisions_set_point`、`decisions_set_tier`、`decisions_set_exclusions`、`decisions_list`
和 `decisions_purge`。它们在本地进程内运行；没有决策相关的 HTTP 路由。面向 agent 的
MCP server 没有任何读取、修改或询问决策的工具。

那个界面上的每个工具都受调用方终端的允许名单（它解析出的 `allowedTools`）把关，该名单
必须包含 `@museloop-ops-mcp-server`（或者 `*`，或者一个能覆盖它的通配符）（#1062）。
`MUSELOOP_TERMINAL_ID` 会被转发到 profile 的 `mcpServers` 映射里的每个 server，所以
server 知道是哪个终端在调用，并读取该终端记录下来的名单。

**列出这个 server 是否授予这些控制，取决于 profile 处在哪种情况，所以要先确认你的
profile 属于哪一种：**

- **没有显式 `allowedTools:` 的** profile（启动时也没有 `--allowed-tools`）会为它自己
  声明的每个 server 追加 `@<server>`（#772 规则，见
  [工具限制](tool-restrictions.md#覆盖规则如何生效)）。所以以键
  `museloop-ops-mcp-server` 声明这个 server **确实会**授予它，对包括 `supervisor` 和
  `reviewer` 在内的每一个角色默认都成立。为了够到 `decisions_off` 而列出这个 server，
  等于把这个 profile 的其他所有控制也都交出去，只有「解除停止」除外。Kiro 的 `tools:`
  字段不是这份名单：单独设置它不会扣留任何东西。
- **钉死 `allowedTools:` 的** profile 只有在名单里点名它时才持有授权。要声明这个 server
  又扣住它的控制，就钉 `allowedTools:` 而不写 `@museloop-ops-mcp-server`；
  `decisions_off` 无论如何都够得着。
- 授权取决于那个固定的选择器，而不是键名。一个自己用别的键声明这个 server 的 profile
  会被追加 `@<that key>`，这道闸门不接受它。agent plugin 提供的 server（在操作员
  agent-plugin 里是 `museloop-ops`）根本不会被追加；由操作员自己点名。这两种情况都要在
  那个键自己的条目旁边加上 `@museloop-ops-mcp-server`。

一个没有授权的绑定终端，在每个运维工具上都会被拒绝，有两条刻意的规则：

- `decisions_off` 没有授权也够得着。它没有参数、只能关 —— 它是操作员的急停开关 ——
  一个需要授权的失效保护不算失效保护。调用它的绑定终端，会以它声称的
  `MUSELOOP_TERMINAL_ID` 被点名，出现在运维 server 日志的一条 WARNING 里，这样一个发现
  节点被停止的操作员就能看到是哪个终端拉下了它。见[工具限制](tool-restrictions.md)。
- 解除停止对任何绑定终端都是拒绝的，无论有没有授权：把 `decisions_set_point` 设为
  `shadow` 或 `on` 会移除停止标记，所以在 MCP 上允许它，就等于让调用方撤销操作员的
  `museloop decisions off`。它需要操作员上下文 —— CLI 上的
  `museloop decisions set <point> <state>`，或者一个运行这个 server 且没有
  `MUSELOOP_TERMINAL_ID` 的 MCP host。这个拒绝是在变更内部强制的，不只是在中间件里：
  `set_point` 取得独占的出口锁，在锁下重新读取标记，在写入任何东西之前就拒绝，并且只有
  在锁下观察到标记时才移除它 —— 所以一个与已在途中的调用并排发布的停止标记会存活下来。
  `decisions_off` 发布它的标记时*不*等待那把锁，因为共享侧在未完成的决策请求全程都被
  持有，而一个要等的急停开关就不是急停开关；一个发现锁忙的操作员设置器会带着一条
  日志警告继续，而不会失去解除停止的唯一途径，而绑定调用者则被拒绝。

操作员上下文 —— 一个没有 `MUSELOOP_TERMINAL_ID` 的 MCP host，这包括操作员 agent-plugin
里的 `museloop-ops`（当客户端在 museloop 之外运行它时）—— 不受限制，可以做上面所有事。
同一个 agent plugin 投递给 museloop 启动的 agent 时，跑在绑定终端里，和其他的一样被
把关（见[Agent Plugins](agent-plugins.md)）。

因此「仅限操作员」的意思是「操作员上下文」：在运维 MCP server 上，一个绑定的 museloop
终端需要 `@museloop-ops-mcp-server` 授权，而解除停止即便有授权也在那里被拒绝。这是一个
同用户的本地控制，不是权限边界：`settings.json` 可以被同一个用户编辑，包括一个拥有
shell 访问权的 agent。同一用户也可以安装 decider 包。并发写设置可能丢失更新，因为现有的
设置写入器不是原子的。

## 把 helper 匹配到模型

### 为什么

一个 decider 可以为临时 helper 定规模：用 `model_tier: "auto"` 时，`model.route` 回答
small、medium 或 large。但它说不出*你的*哪个模型适合这个任务。我们测试托管版 Jev
decider 时发现，它完全无视模型名、模型映射以及任何点名模型的提示；它只凭复杂度判断
每一个任务，而且判断得不错。

所以 museloop 把这件事拆开。decider 只回答关于**任务**的四个固定的 yes/no 问题，而
museloop 在本地把答案匹配到**你的模型**，依据是你在 `settings.json` 里声明的事实。你的
模型清单、成本和窗口永远不离开这台机器，而 decider 看到的任务文本和它在 `model.route`
时看到的完全一样。

| 特性决策点 | 问什么 | 对一个确信的 `yes`，museloop 做什么 |
| --- | --- | --- |
| `task.long_context` | 是否必须一次性容纳极大量文本？ | 优先选一个声明的窗口至少为 `long_context_tokens` 的模型 |
| `task.deep_reasoning` | 是否需要长链条的谨慎推理？ | 优先选一个声明 `good_for` 包含它的模型 |
| `task.read_only` | 是否只读和汇报？ | 优先选一个声明 `good_for` 包含它的模型 |
| `task.needs_network` | 是否需要联网？ | 对路由无影响。当 helper 没有 `web_fetch` 时，它给委派注记加一条提示；工具永远不变 |

它**默认关闭**，而且任何疑虑都意味着沿用今天的行为：没有特性被标记、没有答案、超时、
目录损坏，或 `museloop decisions off`，都会以 decider 的规模在创建者的 CLI 上跑 helper。

### 快速开始

1. **声明你的模型**，写在 `settings.json` 里，和映射它们的 `model_tiers` 放在一起，并设置
   `ephemeral.max_tier`：它是匹配最多能把 helper 抬到多高的层级。目前还没有写这个目录的
   CLI；直接编辑文件。

   ```json
   {
     "model_tiers": {
       "claude_code": {"medium": "claude-sonnet-5-5", "large": "claude-opus-5-5"}
     },
     "ephemeral": {"min_tier": "medium", "default_tier": "medium", "max_tier": "large"},
     "decisions": {
       "match": {
         "version": 1,
         "long_context_tokens": 500000,
         "models": {
           "claude_code": {
             "claude-sonnet-5-5": {"context_tokens": 200000, "cost": "medium"},
             "claude-opus-5-5": {"context_tokens": 1000000, "cost": "high", "good_for": ["deep_reasoning"]}
           }
         }
       }
     }
   }
   ```

   窗口和成本是你的声明；museloop 不做验证。没有 `ephemeral.max_tier` 层级就永远不会
   被抬高，所以一个只有大模型能覆盖的需求会得到 `no_cover`。一个 `model_tier: "auto"`
   的 helper 需要 `ephemeral.min_tier` 和 `max_tier`，而且 `default_tier` 必须和
   `max_tier` 一起设置；从 `min_tier` 到 `max_tier` 的每一个层级都必须在 `model_tiers`
   里。

   要在不问 decider 的情况下看看一次启动会得到什么：
   `museloop decisions match explain --needs long_context --size medium --options claude_code --tier-auto`
   会选中 `claude_code/large`（`rule: covered`）。

2. **检查声明：** `museloop decisions match check`。它会点名 `model_tiers` 没有映射的
   声明、你声明了但没被映射的模型，以及什么覆盖了 `long_context`。

3. **先从 shadow 开始。** 把这些特性绑定到一个声明了全部四个特性决策点的 decider 包上，
   并让 `model.route` 保持 on：

   ```bash
   museloop decisions set model.route on --decider <name>
   museloop decisions set task.features shadow --decider <name>
   ```

   helper 启动得和以前完全一样。每次启动会记录那四个答案
   （`museloop decisions list --point task.long_context`），以及它*本来会*做出的匹配，
   记在它的 `model.route` 记录上（`match_rule`、`match_pick`）。

4. **当 shadow 记录看起来对了就打开：**
   `museloop decisions set task.features on --decider <name>`。

### 一个 Claude Code 与 Codex 的例子

一个 Claude Code 主管创建了一个 helper，带 `provider: "auto"`、`model_tier: "auto"` 和
`tools: ["fs_read", "fs_list"]`。它的任务是：*「读完整个支付服务，把 charge API 的每一个
外部调用方都映射出来。只做汇报。」* decider 回答 `long_context` 是 0.98、
`read_only` 是 0.97，另外两个是 no，而 `model.route` 是 medium 0.90。

**只用 Claude Code**（今天现实中的情况），匹配会在创建者的 CLI 上选层级。medium 的模型
窗口是 200,000 token，large 的是 1,000,000，所以 `long_context` 只在 `large` 上被覆盖。
层级从 medium 抬到 large，在 `max_tier` 之内：

```text
ran on claude-opus-5-5 (auto: medium 0.90, matched long_context -> large)
```

**把 Codex 作为第二个选项**，匹配还可以在 CLI 之间调动 helper，但只能在你声明的
`ephemeral.provider_route.equivalent` 集合之内。在今天的能力表上，Claude Code 是 `hard`
而 Codex 是 `advisory`，所以一个同时点名两者的集合会被拒绝，而匹配的 CLI 那一半目前还
不做路由。它要等到第二个 `hard` 或 `sandboxed` 的 CLI 可以被路由时才生效，比如受控的
Codex 启动，或者等 museloop 能路由到 Kiro 之后（Kiro helper 已经是 `hard`，但
`provider.route` 还选不了 Kiro）。那时，把 `provider.route` 绑定到内置匹配器
（`museloop decisions set provider.route on --decider match`）并有这些声明：

```json
"codex": {
  "gpt-5.5":     {"context_tokens": 256000,  "cost": "low",    "good_for": ["read_only"]},
  "gpt-5.5-pro": {"context_tokens": 2000000, "cost": "medium", "good_for": ["read_only"]}
}
```

一旦 Codex 是 `sandboxed`，`museloop decisions match explain` 会打印：

```text
$ museloop decisions match explain --needs long_context,read_only --size medium --tier-auto --options claude_code,codex
catalog v1 · hash hmac:9f2c… · long_context_tokens 500000
options: claude_code (hard), codex (sandboxed) · tiers: medium..large (size medium, ceiling large) · fallback claude_code

candidate           model              context  cost    long_context  read_only
claude_code/medium  claude-sonnet-5-5  200000   medium  -             -
claude_code/large   claude-opus-5-5    1000000  high    yes           -
codex/medium        gpt-5.5            256000   low     -             yes
codex/large         gpt-5.5-pro        2000000  medium  yes           yes        ◄ pick

rule: covered (long_context, read_only) · tie-break: only · pick: codex/large
```

于是 helper 在 Codex 的沙箱类别（只读或 workspace-write、无网络）里跑
`codex --model gpt-5.5-pro`，在那里工具原子是建议性的，而 Codex 始终有一个受约束的
shell；注记是
`ran on gpt-5.5-pro (auto: medium 0.90, matched long_context+read_only -> codex large)`。

**今天**同一条命令会打印 `codex (advisory)` 和
`rule: rejected · runs the default: claude_code/medium`，因为 Codex 是 `advisory`，而匹配
从不把一个 advisory CLI 与一个 hard CLI 配对。

### 目录：`decisions.match`

| 键 | 含义 | 规则 |
| --- | --- | --- |
| `version` | schema 版本 | 必须是 `1` |
| `long_context_tokens` | 「极大」对你意味着多少 | 1,000 到 100,000,000 之间的整数；默认 500,000 |
| `ignore_features` | 匹配不会使用的路由特性（它们仍然会被问、被记录） | 由互不相同的 `long_context`、`deep_reasoning`、`read_only` 构成的列表；默认 `[]` |
| `models.<provider>.<model_id>` | 一个你在该 CLI 上运行的模型 | provider 是 museloop provider ID；模型 ID 遵循模型 ID 规则 |
| `context_tokens` | 它的窗口 | 必需；1 到 100,000,000 之间的整数 |
| `cost` | 你的相对成本 | 必需；`low`、`medium` 或 `high` |
| `good_for` | 它适合哪些特性 | 可选；互不相同的 `deep_reasoning` 和 `read_only`。`long_context` 来自 `context_tokens`，而 `needs_network` 从不参与路由，所以这两者都不被接受 |

不接受其他任何键，也没有任何字段接受自由文本。一个声明永远不会新增一个模型：没有任何
`model_tiers` 层级映射的模型 ID 是**不可达**的。它会被保留并给出警告，永远不会被使用。

| 问题 | 效果 |
| --- | --- |
| 这个块缺失 | 目录为空：什么都覆盖不了任何需求，于是每个 helper 都按今天的方式运行 |
| 不是一个对象；`version` 缺失或不是 1；`models` 不是一个对象；出现未知的顶层键；`long_context_tokens` 或 `ignore_features` 不合法 | **每次启动的匹配都关闭**（`match_rule: catalog_invalid`），helper 按今天的方式运行 |
| 未知 provider；不合法的模型 ID；某个声明的值不合法、缺键或有未知键 | **那一条被丢弃**，并给出指明其键路径的警告 |

### 匹配如何挑选

1. **需求。** 被回答为 `yes` 且达到或超过 `confidence_threshold` 的路由特性，减去
   `ignore_features`。一个都没有时，helper 按今天的方式运行（`none_needed`）。
2. **候选。** 这次启动的选项里的每一个 CLI，在区间内的每一个层级，只要 `model_tiers`
   有映射。选项是 `provider.route` 的那些（#1099）：创建者的 CLI 加上其等价集合里通过
   每一条策略规则的成员。区间从 decider 的规模（绝不低于它）一直到 `max_tier`，但这只
   在 `model.route` 处于 on 且它的答案被应用或封顶时成立。否则区间就是 helper 自己的
   层级，而且只有 CLI 能变。
3. **最佳覆盖。** 优先选覆盖最重要需求的候选（先 `long_context`，再
   `deep_reasoning`，再 `read_only`）。如果没有任何候选覆盖任何需求，helper 按今天的方式
   运行（`no_cover`）。
4. **平局。** 先比声明的成本更低，再比层级更低，再比创建者的 CLI，最后比能力表里的
   顺序。记录会指出是哪一步定下来的。

匹配绝不扩大任何东西：不选选项之外的 CLI，不选区间之外的层级，不选 `model_tiers` 之外
的模型，而且工具永远不会被读取或修改。一道防御性检查会拒绝任何把 `advisory` CLI 与
`hard` 或 `sandboxed` CLI 配对的挑选（`rejected`）。

**什么可以被抬高（#810）。** #810 的规则为匹配而修改，且只针对层级。decider 仍然永远
不能抬高一个 helper 的层级、provider 或工具。museloop 自己的本地匹配可以抬高一个
helper 的层级，但只能抬到你在 `decisions.match` 里声明的模型，且不能超过
`ephemeral.max_tier`。它绝不抬高 provider 或工具。

| `task.features` | `provider.route` | `model.route` | 会发生什么 |
| --- | --- | --- | --- |
| off | 绑定到 `match` | 任意 | 与今天完全一样。`provider.route` 记录写 `no_features`。 |
| shadow | 任意 | 任意 | 这些特性在后台被问。本来会做出的匹配被记录，什么都不应用。 |
| on | on，绑定到 `match` | on | 匹配选出 CLI 和层级 |
| on | on，绑定到 `match` | off、shadow 或一个显式层级 | 匹配在 helper 的层级上选出 CLI。不抬高。 |
| on | off、shadow、只有一个选项或另一个 decider | on | CLI 像以前一样被决定；匹配在它上面选出层级，可以抬高 |
| on | off | off | 不做匹配，但每次启动仍会做一次特性调用并记录那四个答案。只有网络提示可能由此而来。 |

### 匹配的记录

每个特性决策点都会得到一条普通记录：`point`（`task.long_context` 之类）、decider、
`answer`、`probabilities`、`confidence`，以及 `outcome` 为 `applied`、`fallback` 带一个
原因（`unsure`、`low_confidence`、`timeout`、`error`、`invalid_answer`、`no_answer`、
`decider_unavailable`）或 `shadow`。

匹配触碰到的 `provider.route` 和 `model.route` 记录会得到这些列。它们在其他地方都是
null，升级也不会回填。

| 列 | 值 |
| --- | --- |
| `match_rule` | `none_needed`、`covered`、`no_cover`、`no_features`、`catalog_invalid` 或 `rejected` |
| `match_needs`、`match_covered` | 特性名的 JSON 列表：需求，以及这次挑选覆盖的需求 |
| `match_tiebreak` | `only`、`cost`、`tier`、`fallback` 或 `order` |
| `match_from` | 在 `model.route` 记录上，是匹配之前的规模；`applied_value` 保存实际跑的层级 |
| `match_pick` | `<provider>/<tier>`；在 shadow 下，是 `on` 本来会跑的东西 |
| `catalog_version`、`catalog_hash` | `1`，以及在 `decision-hash.key` 下对已校验目录的 HMAC |

一条由匹配器回答的 `provider.route` 记录会写 `decider: match` 和
`decider_version: match-1`。被应用时，它的 `answer` 和 `applied_value` 是选中的 CLI，
`probabilities` 是 `{CLI: 1.0}`。否则它的 outcome 是 `fallback`，原因是 `no_match`。
记录从不保存目录本身，遥测也只多一个 `museloop.decision.match_rule` 标签。

### 可能出什么问题

| 症状 | 可能原因 | 修法 |
| --- | --- | --- |
| 每条特性记录都说 `decider_unavailable` | 绑定到 `task.features` 的 decider 没有声明全部四个特性决策点 | 安装一个声明了它们的包版本，或绑定另一个 decider |
| `match_rule: no_features` | 特性关闭了，或者特性请求超时或失败（见特性记录的 `reason`） | JevK5 是依次回答这四个问题的，所以调高 `on_timeout_ms` 或让 `task.features` 保持 shadow |
| `match_rule: none_needed` | 没有特性被回答为 `yes` 且达到或超过 `confidence_threshold` | 通常是正确的。查一下特性记录的 `confidence`，或为你的 decider 调阈值 |
| `match_rule: no_cover` | 选项和区间里没有可达的、已声明的模型覆盖这个需求 | `museloop decisions match check`；声明该模型；在 `model_tiers` 里映射它；检查 `max_tier` |
| `match_rule: catalog_invalid` | `decisions.match` 里有结构性错误 | `museloop decisions match show` 会指出它 |
| 层级永远不抬 | `model.route` 没开、它的答案是不确定或信心不足，或者规模已经是 `max_tier` | 打开 `model.route`，或调高 `max_tier` |
| CLI 永远不变 | 这次启动只有一个选项：没有有效的等价集合，或 `provider.route` 没绑定到 `match` | 在今天的能力表上属于预期；见上面的例子 |
| 注记以网络提示结尾 | decider 说任务需要网络，而 helper 没有 `web_fetch` | 如果真的需要，就在 spec 里授予 `web_fetch`。这个提示永远不改工具 |

### 常见问题

**我的模型清单会离开这台机器吗？** 不会。decider 拿到的任务文本和描述与 `model.route`
的请求相同，只是多了四个固定问题。这个请求有一个测试会拿它和 `model.route` 的请求比较。

**匹配能跑我没映射过的模型吗？** 不能。模型总是来自 `model_tiers`；声明只是描述它。

**任务文本能左右它吗？** 能，就像能左右 `model.route` 一样。影响被你的选项、`max_tier`
和 decider 自己的规模答案限定住。最坏情况是在一个允许的 CLI 上跑最贵的允许模型。
先用 shadow。

**为什么绝不低于 decider 的规模？** 规模是 decider 对任务复杂度的判断，而它擅长这个。
匹配只补充规模表达不了的某种能力。

**Jev 还是 JevK5？** museloop 这一侧完全相同：同样的问题、请求、匹配和记录。为你绑定
的 decider 调 `confidence_threshold` 和 `on_timeout_ms`。某个特性被答得很差，正是
`ignore_features` 存在的理由。只把 `task.features` 绑定到声明了全部四个 `task.*` 特性
决策点的 decider 包；换成不声明它们的，每条特性记录都会说 `decider_unavailable`。
查一下那个包自己的 README，看它声明了哪些决策点。

**我怎么知道一个 helper 为什么跑在那里？** 它的 `model.route` 和 `provider.route` 记录，
以及带上记录的 `match_needs`、规模（`match_from`）、`options` 和创建者 CLI 的
`museloop decisions match explain`。它会打印同样的挑选、规则、平局判定和哈希。

**已安装（非临时）的启动呢？** 这个版本不支持。只有临时 helper 会问这些特性。

## 记录与遥测

节点的 SQLite `decision_records` 表在 shadow 或 on 模式下为每次启动的每个决策点保存
一条记录。记录包括 `state`、`decider` 和 `decider_version`、`fallback_value` 和
`fallback_source`、`answer`、`probabilities` 和 `confidence`、被封顶的候选
（`candidate_value`、`candidate_model`）、`applied_value`、`outcome`、`latency_ms`、
`reason`、`terminal_id`、`launched_model` 以及它是否被遵守（`model_honored`）。它们还
保存 `message_hash`、`hash_key_id` 和 `message_bytes`。一条 `provider.route` 记录还保存
`options`（这次启动的选项，一个 JSON 列表），以及兜底的执行标签
（`fallback_enforcement`）和所应用 provider 的执行标签（`applied_enforcement`）；这三列
在其他每条记录上都是 null。在一条 `provider.route` 记录上，`provider` 是这次启动所跑的
provider，而 `fallback_value` 是创建者的；同一次启动的 `model.route` 和 `effort.route`
记录则指出它所跑的 provider。升级会新增这三列且不回填。本地匹配器还会给它触碰到的
`provider.route` 和 `model.route` 记录加上八个可空列；见[匹配的记录](#匹配的记录)。
`museloop decisions list` 把每一列都打印为 JSON。`target_kind` 是 `installed`、
`ephemeral` 或 `workflow`；`workflow` 标记脚本工作流自己的那一步。在该列出现之前写入
的记录 `target_kind` 保持 null：升级新增该列且不回填。策略模型兜底把层级记作
`fallback_value`；被映射的模型只在有绑定时才出现在 `launched_model` 里。on 模式的强度
答案，无论被应用还是被封顶，都承载在启动计划里；只有一个临时 `effort: "auto"` 的启动会
通过该计划应用它。和每次启动的每条记录一样，强度记录在绑定时也会拿到这次启动的
`launched_model` 和 `model_honored`。一个不声明强度支持的 provider 会把 `effort.route`
记作 `not_honored` 而不询问；只有 Claude Code（在原生 agent 之外）、Codex 和 Kiro
helper 声明它。当 provider 已被构建、且它的启动已完成或已被安排时，一次启动就被记为
已启动。一次延迟的启动失败会把记录更新为 `launch_failed`，而不发出第二个决策 span。
一次被取消的延迟启动也会把先前已启动的行改为 `launch_failed`，同样不发第二个 span。

`not_launched` 和 `launch_failed` 标记的是不同的失败点。`not_launched` 意味着启动在
一次创建尝试之前就被拒绝或放弃了：创建者的委派上限直接拒绝它，而每一条创建路径
（`POST /sessions`、`POST /sessions/{name}/terminals`、`POST /terminals/run-step`）也会在
其 handler 返回之后，于一个 `finally` 块里把仍是 `pending` 的任何记录重新绑定为
`not_launched`。正是这个 `finally` 绑定，让按节点的终端上限拒绝
（`MUSELOOP_MAX_TERMINALS`/`server.max_terminals` 已达上限）最终也是 `not_launched`，
尽管它比上限检查更早、且独立于上限检查而抛出。`launch_failed` 则是指确实做过一次创建
尝试但没有完成：一旦那次尝试开始，任何其他异常都会绑定为 `launch_failed`；当延迟启动
失败或被取消的延迟启动把先前已启动的行改回来时，状态也一样，两种情况都不发第二个决策
span。尝试在终端上限检查之后紧接着开始，所以在那个点之后抛出的任何其他校验拒绝 ——
一个不可用的临时 profile、一个 v3（`kas`）请求、一个给非 Kiro provider 的引擎，或者一个
`caller_ceiling` 冲突 —— 都会绑定为 `launch_failed`，尽管实际上还没有分配任何东西。

记录从不保存任务消息、描述、提示词或工作目录。它们也不保存目的，只是在临时 agent 的
名字里会包含目的：`agent_profile` 记录那个名字，而临时名字里包含目的。
消息、描述和目的在每次 decider 调用之前都会被脱敏，固定表也一样。已安装 profile 的名字
和角色是有界且脱敏的事实；临时目标不发 profile 名字或角色。作为替代，临时目标发它脱敏
后的目的，以及在创建者写了描述时发脱敏后的 `profile_description`；它绝不发创建者简报。
一个其同意书绑定了它所收到字段的 decider，在看到临时描述之前需要新的操作员同意。
消息哈希是脱敏后规范化消息的带密钥 HMAC，带一个密钥标识；哈希绝不会被发给 decider。

HMAC 密钥是数据库目录下的 `decision-hash.key`，权限 0600。创建时发布一个完整写入的
临时文件，并带一个无法替换既有密钥的链接。发现一个带组或其他访问权限的密钥文件时，
读取它会被限制到 0600；如果做不到，这个密钥不会被使用，不会写入任何记录，并有一条
警告指出该文件。要恢复就限制或删除该文件；删除它会开启一个新密钥，和轮换一样。
轮换会移除密钥；下一个写入者会创建一个新的，在线写入者不需要重启就会使用它。被清空的
记录会被删除。轮换会切断与未来记录的关联；它无法撤销已经复制到别处的密钥。要在没有
启动在途时轮换：清空运行期间写入的记录会保留来自旧密钥的哈希，且不会被清空。
在没有密钥的情况下导出的记录集无法确认猜测出的消息。同一个用户可以读取密钥和数据库。

保留期默认 90 天，与终端保留期无关。启动时的清扫会把待处理的决策工作标记为
interrupted、把待处理的启动标记为 unknown；被拒绝的行仍然是 done/not-launched。
存储错误会被记录，不会让一次启动失败。被拒绝的启动在插入时发出遥测，shadow 任务在
决定之后发出，其他记录在第一次绑定时发出。每条记录只发出一次。一个在其启动之前就完成
的 shadow 决策在绑定时发出，不带启动模型和被遵守标志；它的记录在绑定时仍然会拿到这两
个。Span 用 `museloop.decision`；指标用 `museloop.decision.requests` 和
`museloop.decision.latency`。不导出任何消息、描述、哈希或概率向量，指标标签也绝不
包含终端 ID。没有 OpenTelemetry 包（`[otel]` extra）时，决策遥测是空操作。

## 诊断

server 在启动时记录一行解析后的设置：置信度阈值、on 和 shadow 的超时，以及每个决策点
的状态和 decider。当其中任何一项变化时它会再记一行：在保存到 `settings.json` 后的
几秒内，或停止标记变化时，否则在下一次启动时。Decider 配置和被排除的 profile 不被记录。

当一个 decider 给不出可用的答案时，server 会记一条警告，指明 decider、决策点和原因：

```text
Decision decider failing: decider=external point=model.route reason=timeout
```

算作失败的原因是 `timeout`、`error`、`invalid_answer`、`no_answer` 和
`decider_unavailable`。内置 `fixed_table` 的 `no_answer` 是例外：那是它在某个没有条目的
profile、角色或临时目标上弃权的方式，不是失败。其他 decider 的 `no_answer` 仍然算失败，
因为它也可能是被吞掉的错误。同一个原因无论持续多久都不会再记日志。换成另一个原因会
再次告警，每个 decider、决策点和原因最多每分钟一次；那一分钟之后仍然存在的失败会在
那时被警告。如果之前记过警告，下一个答案会记一行 `Decision decider recovered`。
`unsure`、`low_confidence` 和 `tier_unmapped` 是答案，所以它们会结束一次失败。
`not_honored` 和 `single_option` 根本不问 decider，也不改变任何东西。

这些行只保存标签：绝不含任务消息、描述、目的、profile、decider 配置或异常文本。
一个名字里含有字母、数字、`_`、`.` 和 `-` 之外字符的 decider 会被记作 `<invalid>`。
记录日志时的错误永远不会改变一个决策或一次启动。

`museloop decisions status` 和运维 MCP 的 `decisions_status` 也会返回
`decider_status`：

```json
{
  "decider_status": {
    "window_hours": 24,
    "since": "2026-10-19T12:00:00+00:00",
    "available": true,
    "deciders": {
      "external": {
        "last": {
          "point": "model.route",
          "outcome": "fallback",
          "reason": "timeout",
          "decision_status": "done",
          "created_at": "2026-10-20T11:58:02.114203"
        },
        "counts": {"timeout": 31, "answer": 4}
      },
      "fixed_table": {"last": null, "counts": {}}
    }
  }
}
```

对每个有记录的 decider，`last` 是它最新的一条记录，`counts` 按原因统计自 `since` 以来
创建的记录数。一条没有原因的记录计为 `answer`，或者在其 shadow 决策未完成时计为
`pending` 或 `interrupted` —— `last.decision_status` 也承载这个区分，所以一条 pending 或
interrupted 的 shadow 记录永远不会被误当成答案。记录时间是 UTC。这些计数与
`museloop decisions list --since <since> --limit <n>` 对同一批记录的结果一致，只要
`--limit` 足够大以覆盖窗口内的每一条记录（最多 10000；`list` 的默认 `--limit` 是 100）。
没有记录的已安装 decider 会以 `last: null` 和无计数列出。没有 decider 的记录不被统计，
比如策略拒绝以及 `decider_unavailable` 或 `out_of_scope` 记录；`museloop decisions list`
会显示它们。

status 以只读方式打开数据库。它从不创建、初始化或迁移数据库，并在数据库缺失或读不了
时报告 `available: false`。`museloop decisions set` 只打印设置。

## Decider 包

一个已安装的包在 `museloop.deciders` 下注册一个类。它的入口点名必须与它声明的名字
相等；这个类声明一个版本和它支持的决策点。museloop 在启动时发现这些名字，只在某个
活跃决策点需要时才构造一个 decider。decider 包是受信任的代码，和任何其他已安装依赖
一样：museloop 会先导入并构造它的类，然后才检查它声明了什么。所有决策点都关闭时，
没有任何 decider 代码会运行。失败会被缓存直到重启。`async decide` 不得阻塞事件循环；
每次调用都有超时。外部 decider 不得通过 agent 工具注册钩子暴露决策访问。核心只捆绑
`fixed_table`；外部 decider 是可选的已安装包。要一步步安装并启用一个，见
[安装运行手册](ephemeral-agents-agent-setup.md)。

## 外部 decider

一个外部 decider 在拿到自己的同意之前什么都不发送。同意、端点披露和密钥处理都属于
那个 decider 包。核心在每次调用前脱敏消息、描述和目的；脱敏用模式移除常见凭据形状，
不构成保证。决策记录不保存任何任务内容。审查那个包的披露说明，以确切了解它发送什么、
发到哪里。

请求还带着 `options`。除了在 `provider.route` 的询问上它都是 null，所以一个现在发送
整个请求的 decider，在模型和强度询问上会多发一个 `"options": null` 键。
`CONTRACT_VERSION` 不变。一个声明了全部决策点的 decider（比如 `frozenset(POINTS)`），
现在在该决策点开启时也会被问 `provider.route`；落在选项之外的答案会以 `invalid_answer`
兜底。

museloop 对每个合资格的委派请求只问一次 decider，在 server 自己的启动检查之前。
一个随后被 server 拒绝的请求 —— 比如因为它超出了创建者的委派上限 —— 已经被发出去了；
它的记录读作 `not_launched`。

外部 decider 只能在持有
`museloop.decisions.egress.egress_permit(point, decider)` 时发送：

```python
async with egress_permit("model.route", "external") as permitted:
    if not permitted:
        return None
    # Check this package's consent before reading its key or sending a request.
    return await send_request()
```

这个许可会取一把非阻塞的共享锁，然后重新检查停止标记、生效的决策点状态和 decider 绑定。
在运行中的 server 里，它使用与引擎相同的启动环境快照。如果锁打不开或拿不到，它就拒绝。
把许可持有到请求完成或被取消；绝不阻塞事件循环。请求可能在运行期间，锁文件不得被删除
或替换。

`museloop decisions off` 创建 `decisions.halt`，把每个决策点写为 off，然后等待在途的
许可持有者结束。等待时间是配置的 shadow 超时加五秒。成功返回要求排空完成、停止标记仍然
存在、且返回的每个决策点都是 off。此时每个遵守许可规则的外部 decider 都已排空，在停止
仍然生效期间无法再发起另一个请求。如果在 off 期间有并发的显式改动重新启用了决策，CLI
会以 1 退出，运维 MCP 报告失败，并请操作员重跑 `museloop decisions off`。该命令不会
在那个更新的动作之上重建标记。超时会产生非零的 CLI 退出码，而停止仍然生效。如果设置
读不出来或存不进去，标记仍会把每个决策点都切到 off，结果会报告 `settings_saved: false`。
在重新启用决策之前先修好设置。

这个标记覆盖设置、环境和启动参数。把任何决策点设为 `shadow` 或 `on` 会移除它；
`museloop decisions set` 随后打印生效的本地状态。运维 MCP 的 `decisions_set_point` 工具
调用的是完全相同的操作员 `set_point` 路径，所以它在同样条件下以同样方式移除标记，返回
新的生效状态而不是打印它。这也可能重新启用其他那些由环境或启动参数选中 `shadow` 或
`on` 的决策点；CLI 和运维 MCP 工具都看不到正在运行的 server 的启动参数。
`museloop decisions status` 会显示 `halted` 以及已安装 decider 的名字、发行版本和
`builtin` 或 `external` 分类，而无需导入它们。外部条目带有标签
“sends data off this machine only after its own consent”。

一个提供 `museloop.deciders` 入口 `<name>` 的发行版还可以提供控制台脚本
`museloop-decider-<name>`，目标是 `main(argv: Sequence[str] | None = None) -> int`。
核心在进程内调用那个函数：`enable <name>` 传 `["consent", *extra]`，`disable <name>` 传
`["revoke", *extra]`，`show <name>` 传 `["status", *extra]`。额外参数会被转发，脚本返回
的退出码成为 CLI 退出码。在名字后面加 `-- --help` 可以请求该包的帮助。一个没有脚本的
decider，包括 `fixed_table`，会报告 “no operator commands for <name>” 并以 2 退出。
授予同意需要该包的交互式 TTY 命令；运维 MCP 能读状态并把一切都关掉，但不能授予同意。

同意是一个同用户的本地控制，不是权限边界。museloop 以你的身份运行，对是谁授予的同意
不做任何核实；一个包对「谁授予的」的记录是来源说明，不是身份主张。任何以你身份运行的
进程，包括一个拥有 shell 访问权的 agent，都能编辑 `settings.json` 或某个包的同意文件，
也能读取该包存储的任何密钥或端点。把 agent 挡在*工具*界面之外的是每个 profile 的工具
限制，现在也包括运维 server：`@museloop-mcp-server` 把关每一个面向 agent 的 museloop
工具，除了四个回调协议豁免（`send_message`、`complete_assignment`、`workflow_return`、
`answer_user_prompt`）和两个由 `discovery` 授予的工具；`@museloop-ops-mcp-server` 把关
除 `decisions_off` 之外的每一个运维工具（#671、#972、#1062）。这两道闸门、豁免以及满足
授权的通配符写法，见[工具限制](tool-restrictions.md)。一个包必须遵守的两条规则完成
其余部分：任何面向 agent 的工具都不得授予同意，且它的同意命令必须需要一个交互式终端。
museloop 自己的面向 agent 的工具不提供同意。这些都不约束一个已经有 shell 的 agent ——
它以你的身份运行。

## 已知限制

- 延迟分配会在 provider 初始化完成之前报告放置位置和计划好的模型。之后仍可能发生启动
  失败；server 突然丢失之后，重启恢复可以记录一条终端侧失败，而决策记录保留它最后的
  启动状态为已启动。
- YAML 工作流启动不会出现在决策记录里。
- 弹性决策记录留在远程节点上，并随它一起丢失。
- 强度路由没有普通委派消费者：已安装的启动从不问 `effort.route`，而只有临时
  `effort: "auto"` 的启动会应用一个已决策的强度。
- 一个阻塞事件循环的 decider 无法被异步超时抢占。
- 任务特性只为临时 helper 被问。用今天的能力表没有任何等价集合能通过校验，所以本地匹配
  可以在创建者的 CLI 上抬高一个 helper 的层级，但无法把它换到另一个 CLI。
  `museloop decisions match` 目前还没有 `declare` 或 `forget` 动词；直接编辑
  `settings.json` 里的 `decisions.match`。
- 匹配优先满足最重要的需求，而不是满足最多的需求。三个路由需求全在时，一个只覆盖
  `long_context` 的模型会胜过覆盖 `deep_reasoning` 和 `read_only` 的模型；
  `match_covered` 指出这次挑选覆盖了什么。一条覆盖最多需求的规则是后续工作。
- 终端记录会暴露启动所用的模型以及它是否被遵守，与决策状态无关；决策字段留在操作员
  记录里。
- 如果一个策略在一次启动和 `create_terminal` 自己的幂等重试之间收紧了，这个重试可能在
  重放既有终端之前就被拒绝。这在身份策略下不会发生。每次重放的委派创建都会写自己的
  `not_launched` 行；在 shadow 或 on 模式下 decider 会被再问一次。
- 一次直接 API 委派到一个已保留的临时名字而没有 claim、且带着 per-call 模型，会在委派
  处被以 HTTP 400 “set the tier in the spec instead of a per-call model” 拒绝。响应不指明
  原因码，也不写任何决策记录。临时启动策略从未看到该请求，所以它也不记录这次拒绝。
  Assign 和 handoff 在发出任何请求之前就会拒绝保留名字。一个已 claim 的启动带着
  per-call 模型时，不问任何 decider，并由临时策略自己拒绝和记录。
- 一个已 claim 的临时启动，只有当它存储的 spec 声明了 `model_tier: "auto"` 时才会问
  `model.route`（见[临时 agent](ephemeral-agents.md#模型档位-auto)）。显式和省略的层级，
  以及没有 claim 的启动，都不问也不写记录。被决策的模型只通过启动计划生效；临时归档
  存储那些记录 id。`effort.route` 以同样方式被问，也只有在存储的 spec 声明了
  `effort: "auto"` 时才问，且在两者都声明时排在 `model.route` 之后；被决策的强度只通过
  启动计划生效，和被决策的模型一样，而在线 profile 保留存储的强度（见
  [Effort `auto`](ephemeral-agents.md#努力度-auto)）。`provider.route` 只有在存储的 spec
  声明了 `provider: "auto"` 时才会被问，且排在所有其他决策点之前；被决策的 provider 只
  通过启动计划生效，而注册表行和在线 profile 保留创建者的 provider（见
  [Provider `auto`](ephemeral-agents.md#provider-auto)）。
- 一次委派在 server 应用创建者的委派上限之前就被决策。一个被上限拒绝的启动（403）仍然
  已经被决策：在 shadow 或 on 模式下，decider 拿着脱敏后的消息被问了一次，而在 on 模式下
  这个拒绝会等那个答案。它的记录是 `not_launched` 且没有终端 ID。本地 assign 和 handoff
  在发送前会检查上限，所以这只影响直接 API 调用、远程放置和已安装策略的拒绝。
