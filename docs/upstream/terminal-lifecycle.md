# 终端生命周期

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概述

museloop 创建的每个终端（通过 `assign` 或 `handoff`）都占用一个 tmux 窗口和一条数据库
记录。在长时间运行的会话里，终端会不断堆积，可能耗尽系统资源。museloop 提供了自动
和手动两条清理路径。

如果你希望已完成的智能体保留下来、方便人们查看它们做过什么，见
[保留已完成的智能体](#保留已完成的智能体用于工作坊与调试)。

## 删除路径

| 删除方式 | 是否保存快照 |
|-------------|----------------|
| 交接成功完成（自动删除） | 是 |
| `delete_terminal` MCP 工具 | 是 |
| `DELETE /terminals/{id}` API | 是 |
| `museloop shutdown --session <name>` | 是 |
| `museloop shutdown --all` | 是 |
| 保留的智能体在空闲窗口期结束后被回收，或为腾位置被回收（[见下文](#保留已完成的智能体用于工作坊与调试)） | 是，在退出命令发出*之前*抓取 |
| 某次流程的下一轮运行回收上一轮的会话 | 否 |
| 进程崩溃 | 否 |

单终端删除的快照来自 `terminal_service.delete_terminal`。会话级关闭
（`delete_session`，两种 `museloop shutdown` 模式都通过 `DELETE /sessions/{name}`
走到它）也会抓快照：采集每个终端的回滚缓冲是拆除流程里明确的一步，而且它刻意在
杀会话*之前*执行，因为回滚缓冲只在面板还在时存在。崩溃会绕过这两条路径，所以什么都
不会被采集。流程回收直接杀掉旧会话，不抓快照。

采集在所有路径上都是尽力而为，不只是会话级：写失败的快照会被记录日志，拆除流程不管
走哪条路径都会继续。所以上表里的「是」意思是这条路径会尝试抓快照，而不是保证一定
成功。

## 快照文件

删除时，会向 `$MUSELOOP_HOME_DIR/logs/terminal/`（默认
`~/.aws/museloop/logs/terminal/`）写入两个文件，都只有你自己能读（0600）：

- `<terminal_id>.scrollback` — 整个面板回滚缓冲的纯文本抓取
- `<terminal_id>.snapshot.json` — 用于恢复的元数据

快照 JSON 结构：

```json
{
  "terminal_id": "...",
  "session_name": "...",
  "window_name": "...",
  "agent_profile": "...",
  "provider": "...",
  "working_directory": "...",
  "allowed_tools": null,
  "caller_id": "..."
}
```

三种文件（`.log`、`.scrollback`、`.snapshot.json`）都会在 `RETENTION_DAYS`（14 天）
之后由清理服务清掉，该服务在服务器启动时运行。

## 恢复

```bash
museloop terminal restore <terminal_id>
```

这会在原会话里、原工作目录处创建一个**普通 shell 窗口**，通过
`cat ... ; exec $SHELL -l` 重放保存下来的回滚缓冲。

限制：

- 原会话必须还在。如果会话已被关闭，恢复会失败。你仍然可以直接读回滚缓冲：
  `cat ~/.aws/museloop/logs/terminal/<terminal_id>.scrollback`
- 恢复创建的是 shell 窗口，不是重新启动的智能体。这个窗口显示旧的输出，但没有连接
  到任何 provider。

## assign 与 handoff 的清理差异

- **handoff** 的终端在成功后自动删除。无需任何操作。
- **assign** 的终端不会自动删除。不再需要该终端时调用 `delete_terminal(terminal_id)`，
  或者等 10 个终端的提醒。

打开[保留已完成的智能体](#保留已完成的智能体用于工作坊与调试)后，两者行为都会变化。

## 启动过程中失败时

终端的窗口和数据库记录在它的 CLI 智能体启动完成之前就已经存在。用 `museloop launch`
时，主管的面板已经活着，而 museloop 仍在等它就绪，所以你可以往里面输入，它也可以把
worker `assign` 到自己的会话里。如果随后启动失败（例如 CLI 在 `provider_init_timeout`
内始终没到达就绪状态），museloop 会撤销这次失败创建所搭起来的东西：

- **其他智能体已经加入了会话**：只移除失败终端的窗口和记录。worker 继续运行并保留在
  列表里，会话也保留 `museloop launch --env` 转发的任何环境变量。museloop 会记一条
  警告，写明它保留了哪些终端。
- **失败终端是它所创建会话里唯一的一个**：整个会话被移除，转发的环境变量也被清除。

每条启动记录都以一个原因收尾。因为另一个终端的创建失败而连带被移除的终端，收尾原因是
`creator_rollback` 而不是 `pane_closed`。这只可能发生在 museloop 检查完其他终端、
执行 kill 之前，有终端加入了会话的那种窗口里，所以很少见。

Claude Code 同样把「在截止时刻明显还在干活」的主管视为已启动，而不是失败。见
[Claude Code：museloop 如何知道它已经启动](claude-code.md#museloop-如何知道-claude-code-已经启动)。

## 终端数量提醒

当一个会话达到 10 个终端时，`assign` 和 `handoff` 的响应里会带上：

> 注意：本会话有 N 个终端。可以考虑对你不再需要的终端调用 delete_terminal。

被保留的智能体也算在这 10 个里。

## 保留已完成的智能体（用于工作坊与调试）

### 为什么

当一个智能体把工作交接给另一个时，museloop 通常在子智能体一干完就结束它。这样能
释放内存、保持会话整洁，但同时也丢掉了唯一能看到**子智能体做了什么、调用了哪些工具**
的地方：它自己的面板。剩下的只有它回传的摘要。

在工作坊或演示里，过程记录才是重点。打开这个设置后，已完成的子智能体保持打开、
保持空闲，任何人都可以打开面板、往上翻，完整追踪到底发生了什么。museloop 之后仍然会
在它自己的节奏里清理它们。

它**默认关闭**。关闭时，本页上的任何行为都不会有变化。

### 快速开始

```bash
museloop config set terminal.keep_finished.enabled true
```

就这些：不需要重启。默认值是按工作坊场景设计的：每个被保留的智能体在最后一次忙碌
之后保留一小时，一个会话最多保留 5 个。要调整就编辑 `settings.json`
（`museloop config path` 会打印它的位置）：

```json
{
  "terminal": {
    "keep_finished": {
      "enabled": true,
      "idle_window_minutes": 60,
      "max_per_session": 5,
      "on_cap": "teardown_oldest"
    }
  }
}
```

| 键 | 作用 | 取值范围 | 默认值 |
|---|---|---|---|
| `enabled` | 为这台机器开启保留 | `true`、`false` | `false` |
| `idle_window_minutes` | 被保留的智能体在 museloop 最后一次看到它工作之后还保留多久 | 1 – 10080（一周） | `60` |
| `max_per_session` | 一个会话最多保留多少个智能体 | 1 – 100 | `5` |
| `on_cap` | 会话满了会怎样：`teardown_oldest` 释放最老的*空闲*保留智能体来腾位置；`dont_keep` 则照常把新的那个拆掉 | `teardown_oldest`、`dont_keep` | `teardown_oldest` |

非法值会被拒绝：`museloop config set` 会说明原因，什么都不写；文件里已经存在的非法值
会在服务器启动时被记日志，并按**关闭**处理，直到你把它改对。

要再关掉：

```bash
museloop config set terminal.keep_finished.enabled false
```

已经被保留的智能体会一直留到它们的窗口期结束（绝不会被丢下不管）。想现在就腾出
空间，自己删掉它们（见[操作者删除](#操作者删除仍然立即生效)）。

### 保留的是什么

只有**子智能体**：这台机器上另一个智能体通过 `assign` 或 `handoff` 启动的终端。
设置打开期间：

- **成功的 `handoff`** 会把它的 worker 留在打开状态。museloop 不发退出命令，也不删除
  任何东西。原来的结果里会写「Worker terminal … was torn down」，现在改为说明 worker
  会保留到什么时候，例如：

  > 已成功交接给 developer（claude_code），耗时 41.20s。Worker terminal
  > 3f9a1c2e 被保留至 2026-11-06 14:05 UTC。这台机器开启了保留已完成智能体
  > （terminal.keep_finished）：……

  run-step 响应里，被保留的 worker 报告 `"torn_down": false`，因为什么都没被删除。

  `museloop agent result 3f9a1c2e` 仍然会打印它最后一次的回答，你也可以打开它的面板。
  在某个智能体面板内部执行的 `museloop agent handoff` 同样按这个方式保留。
- **智能体对空闲 worker 调用 `delete_terminal`**（主管在 `assign` 之后做清理）时，
  会保留这个 worker，工具也会把这一点告诉智能体。智能体不需要再做任何事。

这个设置优先：在第一阶段，没有任何调用可以选择退出。

和以前一样不被保留的：

- workflow 步骤（YAML 和脚本 workflow）以及 flows；
- 远程 worker（`target_host`）；
- **超时或失败**的 worker：它们本来就没被拆掉，现在也不会；
- 智能体在 worker **仍在工作时**删除它：这是取消，所以会删掉，并且会告诉智能体为什么
  没有被保留；
- 不是任何智能体启动的终端，比如会话自己的 conductor，或者你从自己的 shell 里用
  `museloop agent handoff` 启动的 worker；
- 面板已经消失的终端，比如某次创建失败、museloop 保留了记录以便重试清理的那种。以这种
  方式失败的交接会报出该终端的名字让你去删掉，而这次删除绝不会变成保留。

worker 没有被保留时，结果里会说明原因（例如会话已满），位置在原来那句「was torn
down」或「was not torn down」之后。

### 查看被保留的智能体

```bash
museloop session status <session> --workers
```

```
ID           AGENT                PROVIDER        MODEL                HONORED  STATUS          KEPT UNTIL
--------------------------------------------------------------------------------------------------------------------
10000000     developer            kiro_cli        unknown              unknown  idle            -
20000000     developer            kiro_cli        unknown              unknown  idle            2026-11-06 14:05 UTC
```

只有在确实有被保留对象时才出现 `KEPT UNTIL` 列；什么都没有保留时表格和以前完全一样。
`museloop agent status <id>` 会为被保留的智能体加上 `kept_until`。Web 界面目前还没有
这个徽标。

通过 API，终端主体（`GET /terminals/{id}`，以及创建终端时返回的主体）现在总会多两个
字段 `"kept"` 和 `"kept_until"`，`GET /sessions/{name}/terminals` 的每一行也都有
`kept_until`。除非终端被保留，它们就是 `false` 和 `null`，设置关闭时也是如此。这些是
追加字段：忽略未知字段的客户端看不出任何变化。交接和智能体删除的响应里还可以带
`keep_note`，说明保留或淘汰的结果。

### 回收器：被保留的智能体怎么消失

museloop 每分钟检查一遍所有被保留的智能体：

- **正在工作**（忙碌，或者在等你回答某个提示）：它绝不会被拆掉，它的窗口期从当下
  重新开始。所以给一个被保留的智能体追问一句，会让它继续留着。**卡在忙碌状态的保留
  智能体——比如卡在没人回答的提示上——会一直留到你删掉它为止**：目前还没有上限。忙碌
  的智能体也不会因为达到上限而被淘汰。
- **空闲超过窗口期**：它会按常规方式被拆掉。museloop **先**保存它的回滚缓冲和
  `snapshot.json`，趁面板还显示着全部内容，然后发出退出命令、关闭窗口，并在它的启动
  记录里记下结束原因（`kept_expired`）。临时助手的名字在此释放，Kiro 助手的私有 home
  （连同它的对话记录）也是直到这次最终拆除才被移除。
- **状态读取失败**：museloop 会放着这个子智能体不动，直到存储的 `kept_until` 之后
  一分钟，再按对待可读的 `unknown` 的方式拆掉它。如果那个时间点已经过去（例如服务器
  停机期间，或系统时钟前跳），可能不会再重试。这即便跨重启也限制了状态读取器出错的
  影响；它有可能终结掉状态读不到的活儿。

会话满了时，`teardown_oldest` 会用同样的方式拆掉最老的空闲保留智能体
（`kept_evicted`），结果里会说明是哪一个。如果会话里所有被保留的智能体都还在工作，
新的那个就不会被保留。如果在状态探测期间被保留的行不断变化，museloop 会在三轮探测后
停下，不淘汰任何东西，并报告新智能体未被保留。如果被选中的淘汰对象恰好在那一刻开始
工作，museloop 会让它继续跑，而不是杀掉正在进行的活；它于是**不再被保留，并会一直
留到你删掉它为止**，结果里也会说明。如果淘汰拆除失败或被推迟，这个子智能体同样不再
被保留，以保证上限成立。museloop 会带上它的终端 ID 发出警告，`keep_note` 说明需要
操作者手动删除（`museloop agent cancel --delete <id>`）；回收器没法重试一个没被标记
的子智能体。

**服务器重启之后**，被保留的智能体和它们的窗口会被记住，回收器继续工作。如果服务器
停机期间某个窗口期结束了，该智能体会在服务器启动时被拆掉。有个限制，在 **tmux**
后端上：重启后 museloop 不会重新挂接到已有面板的输出，所以它看不到被保留的智能体
是否在干活。它的状态读作 `unknown`，而 museloop 把 `unknown` 当作空闲：即使有人正在
它的面板里输入，它也会在存储的窗口期结束时被拆掉，它也可能因为达到上限被淘汰，而
智能体对它调用 `delete_terminal` 算保留、不算取消。任何状态读取返回 `unknown` 时同理。
在 herdr 上，museloop 直接从 herdr 读取状态，所以这个重启限制不适用。

### 操作者删除仍然立即生效

控制权一直在你手里。以下操作总是立即删除，无论是否被保留：

- `museloop agent cancel --delete <id>`
- `museloop shutdown --session <name>` 和 `museloop shutdown --all`
- Web 界面上的关闭按钮
- `DELETE /terminals/{id}` 和 `DELETE /sessions/{name}`，以及任何不带下面那个标志的
  其他 API 调用

只有智能体一侧会请求保留：

- `delete_terminal` 工具，以及 `museloop agent handoff` 在交接成功后自己发起的删除，
  会在请求里带上一个标志：`DELETE /terminals/{id}?keep_if_enabled=true`；
- `handoff` 工具通过它自己的 run-step 请求形状来表达这个请求。

无论保留是否开启，这个标志都会发出去；关闭时服务器会忽略它并照旧删除。这个标志是
便利措施，不是安全边界：一个有 shell 的智能体仍然可以用 `museloop agent cancel
--delete` 删掉一个 worker。它只能把删除变成保留，永远无法阻止删除。

### 限制、内存与 token

- **内存：** 每个被保留的智能体就是一个空闲的 CLI 进程。窗口和 `max_per_session`
  限定了数量上限。被保留的智能体也计入 `server.max_terminals`，被保留的临时助手还
  计入 `ephemeral.max_live_per_session`。
- **Token：** 空闲的 CLI 不消耗 token。给被保留的智能体多问问题就会消耗。
- **不会多复制任何东西。** 保留一个智能体不归档任何东西：它的回滚缓冲和日志仍是
  一贯的 0600 文件，在最终拆除时才写入。
- **被保留的智能体依然是活着的智能体。** 它保留原有的工具（临时助手保留它封顶的
  工具上限），同一会话里的其他智能体仍然可以给它发消息。

### 排障

| 你看到什么 | 为什么 | 怎么办 |
|---|---|---|
| handoff 的 worker 还是消失了 | 设置是关的，或者值非法 | `museloop config get terminal.keep_finished.enabled`；在服务器日志里找 `terminal.keep_finished is invalid` |
| `museloop config set` 提示「must be a whole number from 1 to 10080」 | 值超出范围，或者不是整数 | 用范围内的整数 |
| 结果里说「Not kept: this session already keeps 5」 | 会话满了且 `on_cap` 是 `dont_keep`，或者所有被保留的智能体都在工作 | 调大 `max_per_session`，或者删掉已经用完的保留智能体 |
| 被保留的智能体没到时间就消失了 | 会话满时它是最老的空闲那个，或者服务器停机期间窗口期结束了 | 调大 `max_per_session` 或 `idle_window_minutes` |
| 智能体删掉的 worker 没有被保留 | 它当时还在工作，所以这次删除算取消 | 预期之内 |
| 被保留的智能体一直不走 | 它卡在忙碌（比如卡在某个提示上），或者它在被淘汰的那一刻开始工作了 | 删掉它：`museloop agent cancel --delete <id>` |

### 常见问题

**这会改变 workflow 吗？** 不会。YAML 和脚本 workflow 步骤以及 flows 拆掉终端的方式
和以前完全一样。

**设置关闭时，主管能保留某一个特定子智能体吗？** 还不能。`handoff` 和 `assign` 上
按次调用的 `keep` 是下一阶段的事。

**被保留的智能体消失后，去哪里读它的历史？** 在它的回滚缓冲文件里，
`$MUSELOOP_HOME_DIR/logs/terminal/<terminal_id>.scrollback`，保留 14 天。
