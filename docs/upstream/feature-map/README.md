# museloop 功能地图

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 为什么要有它

编程助手会照抄看到的东西，并靠猜来判断某个东西叫什么。museloop 有很多活动部件：13 个真实 provider 加一个 mock（`ProviderType`，`models/provider.py:4-21`）、三种终端后端（`tmux`、`herdr`、`herdr-app`；`backends/factory.py:27-107`）、会话、终端、收件箱、工作流与记忆。关于如何检查每个部分的事实散落在 `docs/`、测试文件、skills 与 PR 讨论串里。其中最有用的恰恰是那些坑：一个状态读起来是一回事，屏幕上显示的却是另一回事。

这张地图为助手（以及指挥助手的人）提供统一的名称，并为每个领域提供一条可运行的检查方式。它也让评审可以要求「把 Drive 这一步的证据给我看」，而不必通读一大段 diff 然后选择相信它。

## 怎么读

每个领域是一个短文件，每个文件回答同样的四个问题：

1. **存在什么：** 该领域的各个部件，采用大家应该使用的名称。
2. **用户怎么触达：** CLI 命令、API 路由、界面页面或配置项。
3. **怎么驱动：** 助手可以运行来验证其工作的命令，以及预期输出。
4. **通常会骗人的地方：** 已知陷阱、不稳定之处与误导性信号，每条都写成「症状 → 原因 → 修法」。

只打开你改动过的那个领域的文件。每个文件都链接到既有文档以获取细节，而不是把内容复制过来。

## 约定

- 命令假定是全新安装，并使用默认服务器 `http://localhost:9889`。
- 示例输出仅作示意，做了重新排版，并用 `…` 省略。像 `museloop-<id>` 和 `<terminal-id>` 这样的 id 代表 museloop 打印出的随机 id。
-「通常会骗人的地方」中的每一条都会引用支撑它的代码或文档（`path:line`，对应该条目最后核对时所依据的提交）。无法对照代码、文档或运行结果核实的条目会标注为「未核实」，让读者知道在依赖它之前需要自行确认。
- 想在不碰你真实 museloop 的前提下驱动某个领域，用一台临时服务器。它需要自己的 home，因为服务锁是按 home 而非按端口加的（见 [server-and-health](server-and-health.md)）：

  ```bash
  export MUSELOOP_HOME_DIR="$(mktemp -d)" MUSELOOP_API_PORT=19889
  museloop init && museloop-server --port 19889
  ```

  在设置同样这两个变量的情况下运行的每条 `museloop` 命令都会连到那台服务器。用完用 Ctrl+C 停掉并删掉该目录。临时 `MUSELOOP_HOME_DIR` 并不能隔离 tmux 或 herdr，参见 [backends](backends.md)。

## 更新规则

改变某个领域行为的 PR，必须在同一个 PR 里更新该领域的条目。否则这张地图就会过时并开始骗人，那比没有地图更糟。

这张地图描述的是产品今天的样子。它与状态页或路线图不共享任何数据。

## 巡检顺序

要回答「我们有没有大范围弄坏什么？」，按以下顺序过一遍各个领域：先基础部分，再会话与委派，然后是其余部分，最后走一遍端到端流程。

| # | 领域 | 覆盖内容 | 文件 |
|---|---|---|---|
| 1 | server-and-health | `museloop-server`、`museloop init`、`museloop info`、`GET /health` | [server-and-health.md](server-and-health.md) |
| 2 | backends | tmux、herdr 与 herdr-app | [backends.md](backends.md) |
| 3 | providers | 各个 `ProviderType` 取值与 `mock_cli` | [providers.md](providers.md) |
| 4 | sessions-and-terminals | `museloop launch`、`museloop session`、`museloop terminal`、`/sessions`、`/terminals/{id}` | 待补 |
| 5 | delegation-and-inbox | handoff、assign、`send_message`、收件箱投递 | 待补 |
| 6 | profiles-and-install | `museloop profile`、`museloop install` | 待补 |
| 7 | tool-restrictions-and-security | | 待补 |
| 8 | workflows | `museloop workflow` | 待补 |
| 9 | flows-and-schedule | `museloop schedule` | 待补 |
| 10 | memory-and-graph | `museloop memory`、vault | 待补 |
| 11 | [ephemeral-agents](ephemeral-agents.md) | `create_ephemeral_agent`、`POST /ephemeral-agents`、`ephemeral.*` | [Drive](ephemeral-agents.md#如何驱动它) |
| 12 | agent-plugins-and-skills | `museloop skills` | 待补 |
| 13 | fleet-and-remote | `museloop fleet`、`museloop worker` | 待补 |
| 14 | [web-ui-tui-and-ag-ui](web-ui-tui-and-ag-ui.md) | 手机端智能体页面、`/terminals/{id}/answer` | [Drive](web-ui-tui-and-ag-ui.md#如何驱动它) |
| 15 | decisions | `museloop decisions` | 待补 |
| 16 | mcp-server-and-apps | `museloop mcp-server` | 待补 |
| 17 | journeys | 跨领域的端到端路径：启动、委派、收回结果 | 待补 |

## 新增条目

从既有文件复制这四个标题。Drive 这一步要真的跑一遍，把真实输出贴上去。每条「通常会骗人的地方」都要引用支撑它的代码或文档，或者标注为「未核实」。然后把该文件加进上表。
