# Kiro CLI provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

<a id="overview"></a>
## 概述

Kiro CLI provider 让 museloop 能够与 **Kiro CLI** 协同工作——这是一个通过基于智能体的对话运作、并可自定义配置文件的 AI 编码助手。

本页介绍如何把 Kiro CLI 作为 museloop 的 provider 使用。若要在 Kiro Crew 面板中使用 museloop，请见 [Kiro Crew](kiro-crew.md)。

<a id="quick-start"></a>
## 快速开始

<a id="prerequisites"></a>
### 前置条件

1. **AWS 凭证**：Kiro CLI 通过 AWS 完成鉴权
2. **Kiro CLI**：按官方说明安装，参见
   [kiro.dev](https://kiro.dev/docs/getting-started/installation/)
3. **tmux**：终端管理所需

```bash
# Check that kiro-cli is installed and on your PATH
kiro-cli --version
```

<a id="using-kiro-cli-provider-with-museloop"></a>
### 在 museloop 中使用 Kiro CLI Provider

```bash
# Start the museloop server
museloop-server

# Launch a Kiro CLI-backed session (agent profile is required)
museloop launch --agents developer --provider kiro_cli --engine v2
```

通过 HTTP API：

```bash
curl -X POST "http://localhost:9889/sessions?provider=kiro_cli&agent_profile=developer"
```

**注意**：Kiro CLI 必须搭配 agent profile——不能在不带 profile 的情况下启动。

`--engine v2` 是显式但可选的，因为 v2 是默认值。`--engine v3`
会选择 Kiro 的 v3 引擎（`kas` 是它早期在 museloop 中的名称，作为别名被接受，
并存储为 `v3`）。v3 属于可选启用，**目前还不是受支持的配置**；参见下方
[Kiro v3（预览）](#kiro-v3预览)。

<a id="kiro-v3-preview"></a>
## Kiro v3（预览）

> **状态：预览中，等待操作员检查清单。** 下方的 v3 启动路径已经
> 构建完成并有单元测试，但在受支持的 kiro-cli 版本上通过完整的操作员
> 检查清单之前，museloop 不会声称支持 v3。在此之前，真实工作请使用 `v2`。

**为什么重要。** Kiro 提供了第二个智能体引擎 v3，并主动引导用户切换过去。
在 v3 上，v2 格式的 agent 文件会被跳过，Kiro 会启动自己的 `Default` 智能体，
它拥有读、写、shell 与 web 工具。因此 museloop 只有在能于任何任务被键入之前
证明该 agent 的权限边界时，才会启动 v3。

<a id="quick-start-v3"></a>
### 快速开始

```bash
# Write one agent file that both engines are meant to load
museloop install reviewer --provider kiro_cli --engine v3

# Launch it on v3
museloop launch --agents reviewer --provider kiro_cli --engine v3
```

`--engine v2` 会再次写入 v2 专用的文件。不带 `--engine` 的重新安装，以及
agent-plugin 的 MCP 刷新，都会保留磁盘上已有的格式。被 Kiro 自带升级器改写过的
文件（带 `kiroUpgrade` 键）在这里算作 v2，因此它会再次得到 v2 文件，
而受限启动会拿它与 v2 的工具名做比对。

<a id="what-museloop-checks"></a>
### museloop 检查什么

在分配任何资源之前：

- kiro-cli 版本在列表中，或符合操作员可选启用的观察准入（见下文）；
- agent 不是无限制的（`*`）；
- profile 的 `kiroConfig.effort`（若有设置）是 `high` 这样的普通档位；
- 除了 `~/.kiro` 之外没有其他 `KIRO_HOME` 传入启动流程；
- `museloop install` 把 Kiro agent 写入 `~/.kiro/agents`，这是 v3 唯一加载它们的位置。
  若 `MUSELOOP_AGENTS_DIR` 指向另一个目录，museloop 检查的文件就不是 Kiro 实际运行的文件，
  因此会拒绝 v3 启动（`kiro_v3_agents_dir_unsupported`）。这项检查比 v2 更严，
  v2 仍允许 `MUSELOOP_AGENTS_DIR`；
- 磁盘上安装的 agent 文件与 `museloop install --engine v3` 针对其授权所写出的内容完全一致，
  且该授权适配本次启动；
- 启动目录及其上级目录中没有 v3 会加载的 `.kiro/` 配置（见 *工作区信任*）。

kiro-cli 启动之后、任何任务被键入之前：

- 屏幕上没有对话框（museloop 永不回答工作区信任对话框）；
- 头部显示了 agent 名称（与 v2 相同）；
- 再次执行工作区检查；
- museloop 再次读取 agent 文件的授权（必须仍然适配本次启动），然后键入 `/mcp`：
  必须正好是配置的那些 MCP 服务器在运行，且每个都带有一个工具。
  当某个服务器仍在加载时，museloop 关闭 `/mcp` 并重新打开，
  直到 `provider_init_timeout` 超时（见 *museloop 等待 MCP 服务器多久*）。
  只有在那之后才键入 `/tools`，这样读取面板时服务器的 tools 已经就位：
  每个工具标签都必须是该授权所带的工具，每个 MCP 工具都必须是授权中点名的工具
  （`@server`，或针对单个工具的 `@server/tool`）。
  标签来自固定版本的引擎 schema：`fs_write` 给出 `code` 工具，它同时带有 `read` 与 `write`，
  因此一个只写授权会同时显示两者。列表长到面板装不下时会逐屏读取
  （见 *museloop 如何读取过长的工具列表*）。

只有到这一步，终端才接受输入。任何一项检查失败，都不会键入任务，并关闭窗口。

启动命令为：

```bash
/usr/bin/env -u ASBX_KIRO_MANDATORY_MCPS -u KIRO_AGENT_CONFIG_DIR -u KIRO_AGENT_ENGINE -u KIRO_HOME \
  kiro-cli chat --agent-engine v3 --trust-workspace --trust-all-tools [--model m] [--effort e] --agent <name>
```

`--effort` 来自 profile 的 `kiroConfig.effort`（若已设置）。

<a id="how-long-museloop-waits-for-mcp-servers"></a>
### museloop 等待 MCP 服务器多久

**为什么重要。** 诸如 `museloop-mcp-server` 这样的 MCP 服务器在 kiro-cli 启动后
还需要几秒才能就绪。在所有配置好的服务器都运行起来之前，museloop 不会键入任何任务：
在那之前，`/tools` 不会列出该服务器的工具，museloop 也无从检查它们。

**museloop 怎么做。** Kiro v3 的 `/mcp` 面板显示的是面板打开那一刻的服务器状态，
并且在保持打开期间不会再变化。重新读取一个已打开的面板，永远看不到此后才启动的服务器。
因此 museloop：

1. 打开 `/mcp` 并读取；
2. 如果某个服务器仍在加载，就关闭面板（Escape）并等待提示符回来；
3. 之后每次尝试前依次等待 1 秒、2 秒、3 秒，然后重新打开 `/mcp`；
4. 一旦所有服务器都在运行就立即停止，转而进入 `/tools`。

museloop 在每次打开后检查耗时。如果自首次打开起 `provider_init_timeout`
（默认 60 秒）已过，而首次检查时仍有服务器在加载，则拒绝启动。在这条拒绝路径上，
不会执行本次打开的关闭/等提示符流程（museloop 只发送一个裸 Escape 并抛出异常）。
超时之后的时间由本次打开的面板与列表读取构成，再加上前一次打开的关闭动作
（如果超时发生时该关闭仍在进行）。因此拒绝最迟在超时后约 7.5 秒到来。
通过时接着读取 `/tools`，它有自己独立的时限（见 *museloop 如何读取过长的工具列表*）。
报错信息会说明 museloop 等待了多久、打开过多少次 `/mcp`，例如：

```text
kiro_v3_mcp_not_ready: MCP servers still loading after 61.5 s (13 opens of /mcp): ['museloop-mcp-server']
```

服务器失败、多余或缺失，都会立刻拒绝，不再重试。`/mcp` 关闭后出现的对话框也一样：
museloop 永不回答它，也不再键入任何内容。

**想等更久**（应对慢速服务器），可在 `museloop-server` 运行处通过
`MUSELOOP_PROVIDER_INIT_TIMEOUT=120` 调高 `provider_init_timeout`（单位：秒），或在
`settings.json` 中：

```json
{ "server": { "provider_init_timeout": 120 } }
```

同一个设置也是 museloop 等待启动时 agent 提示符的时长
（见 [配置](configuration.md)）。

**想看某个服务器启动花了多久**，用 `MUSELOOP_LOG_LEVEL=DEBUG` 运行 `museloop-server`。
此时 museloop 会记录每次 `/mcp` 打开相对首次打开的时间，以及每个服务器的状态。
在默认级别 `INFO` 下，这些行不会输出。

<a id="how-museloop-reads-a-long-tool-list"></a>
### museloop 如何读取过长的工具列表

**为什么重要。** museloop 必须在键入任务之前看清 `/tools` 的每一行：
没看到的行可能是一个该授权并不允许的工具。但长列表装不进一屏。
Kiro 会显示能放下的行数，即面板高度减九（至少五行），并在下方画出 `↓ more`。
一个只带 `fs_read` 和 `@museloop-mcp-server` 的 helper 已经就有 36 个标签：
`read`，加上 `museloop-mcp-server` 的 35 个工具。

**面板顶部去哪了。** Kiro 把面板画在输入框的位置，会话提示信息之下，
并在其下方留出三行空白。因此一旦列表滚动，面板总比面板区高出两三行，
它的顶部若干行（包括标题）会越到面板区顶行之上进入回滚缓冲。
不滚动的列表也可能溢出：在 museloop 的 50 行 tmux 面板上，
超过约 40 个标签就会溢出。因此每次 `/tools` 读取都是面板区加上它近期的回滚内容：
- **tmux**：可见面板区及其上方 100 行（`capture-pane -S -100`）；
- **herdr**：面板区最后 100 行（`pane read --source recent --lines 100`）。
  在高于约 97 行的 herdr 面板中，滚动的面板放不进这次读取，于是被拒绝。

每次读取必须恰好包含一个 `/tools` 标题，且面板页脚之后除空行外不得有其他内容，
因此 museloop 读到的面板必须是面板区上的最后一样东西。

**面板区上方的旧行。** 默认情况下 Kiro 保留回滚缓冲（其 `chat.preserveScrollback` 设置为开，
museloop 不去动它）。当一帧发生变化时，Kiro 只重绘面板区自身的行，
所以已经在面板区上方的行会保留它们离开时的文本。
- **在 12 行及以上的面板区上**，这些行只是提示信息、标题、标题下的分隔线
  和搜索行，在列表滚动期间不会变化。因此读取到的就是当前整个面板。
- **低于 12 行时**，列表自身的行也会越到面板区上方，第一次按下 Down 之后，
  读到的就是标题下方的旧行。museloop 会拒绝。

把旧行排除在外的是这项检查：每一屏都必须恰好是上一屏整体下移一行；
「只有一个标题」这条规则只能抓住面板的副本，
因为保留了每一帧溢出内容的终端会留下这些副本。

**museloop 怎么做。**

1. 打开 `/tools` 并读取第一屏。
2. 只要该屏以 `↓ more` 结尾，就按一次 Down，使 Kiro 的列表下移一行，然后重新读取该屏。
   新的一屏必须正好是旧的一屏下移一行：相同的标题、相同的行数、
   旧行去掉最上面一行、底部新增一行。尚未重绘的屏幕会被再次读取，
   每 0.5 秒一次，最多约 2.5 秒。
3. 当某屏不再有 `↓ more` 时，拼接各行并按 Escape，然后等待空提示符回到面板区，
   与 `/mcp` 之后一样。
4. 校验拼接后的列表，方式与校验一个能放下的列表相同：没有重复行，
   行数与标题声明的完全一致（`/tools · 36 tags`），且每个标签和 MCP 工具都被该授权允许。

例如在 30 行的面板区上，Kiro 会显示 36 个标签中的 21 个，所以 museloop 按 15 次 Down；
在 24 行的面板区上，按 21 次。tmux 与 herdr 上都是如此。
在低于 12 行的面板区上，按一次 Down 后就会拒绝（见上文）。

Down 是 museloop 唯一送进面板的按键。只有当刚读到的屏幕显示面板带 `↓ more`
且没有对话框时才会送出。museloop 绝不会在面板的搜索框里输入内容。
若出现对话框，museloop 不按任何键就拒绝，连 Escape 也不按。

**可能耗时多久。** 这次读取受 `provider_init_timeout` 约束
（默认 60 秒；见 *museloop 等待 MCP 服务器多久*），从首次按下 `/tools` 键开始计时，
并在每次按 Down 前检查，因此超时拒绝最迟在该时限后一屏的等待（约 2.5 秒）到来。
这次读取与 museloop 最后等待提示符共用同一个时限：长时间滚动会压缩最后的等待时间，
最低约 2.5 秒，而不是额外叠加一个时限。

**何时拒绝。** 以下每一种都以 `kiro_v3_tools_mismatch` 开头，且不会键入任何任务：

| 报错信息结尾 | 发生了什么 | 修复方式 |
|---|---|---|
| `the /tools panel did not move down by one row` | 某一屏跳过了行、在等待期内没有重绘，或在 museloop 读取期间其行数或行内容发生变化；或者面板区高度低于 12 行，导致读取包含了面板区上方的旧行 | 把面板区调整到至少 12 行高；否则重试，若仍然存在则上报 |
| `the panel declares N tags but M are visible` | 标题计入的若干行从未显示出来 | 上报 |
| `the /tools panel shows [...] more than once` | 同一行出现了两次 | 上报 |
| `the /tools panel shows more rows than the N it declares` | 列表延续到了超过标题中声明的数量 | 上报 |
| `the /tools panel was still scrolling after N s (M of N tags read)` | 在最后一屏之前 `provider_init_timeout` 已过 | 把面板区加高，或调高 `provider_init_timeout` |
| `no complete /tools panel on screen` | 原因之一：面板标题不在读取范围内（herdr 面板区高于约 97 行），或读取中含两个标题（回滚缓冲里残留旧帧） | 把 herdr 面板区改矮；若仍然存在则上报 |
| `something is drawn below the /tools panel` | 面板不是面板区上的最后一样东西 | 上报，并附截图 |
| `a dialog appeared on /tools; it was not answered and nothing more was typed` | museloop 读取列表时弹出了对话框 | 上报，并附截图 |
| `the prompt did not return after /tools` | 按 Escape 后，空提示符未能在约 2.5 秒内回来 | 重试；若仍然存在则上报 |
| `a dialog appeared after /tools closed; it was not answered and nothing more was typed` | 弹出了对话框而不是提示符 | 上报，并附截图 |

一种保持数量不变、且只改动 museloop 已经滚动过的行的变化，是察觉不到的；
就像一个能放下的列表刚读完之后立刻发生的改动一样。

**尚未在实机上见过。** 以上结论依据 kiro-cli 3.0.0 中 Kiro 自带终端 UI 的代码，
2.37.0 中与之相同。这覆盖了 `↑ more` 与 `↓ more` 行、单行的 Down、
计数所有行的标题、面板下方保留的三行，以及溢出一帧如何重绘：
默认 Kiro 只重绘面板区并保留其上方的行原样不动
（关闭 `chat.preserveScrollback` 时，它会清空回滚缓冲并重写整帧）。
一次实机 helper 运行的 herdr 历史确实显示了打开面板的顶部（含标题）位于面板区之上。
但至今还没有在任何后端上完整读过一遍滚动过的 `/tools` 面板。
若 Kiro 的画法不同，museloop 会拒绝启动：它绝不放过一个自己没完整读过的列表。
当 Kiro 的图标被关闭（`v more`），或处于其屏幕阅读器布局时，该面板同样被拒绝。

<a id="supported-kiro-cli-versions"></a>
### 支持的 kiro-cli 版本

| kiro-cli | v3 引擎 | 状态 |
|---|---|---|
| 2.35.1 | `@kiro/agent` 0.66.70 | 已实测 |
| 2.36.0 | `@kiro/agent` 0.66.70 | 等待操作员验证：除非操作员可选启用（见下文），否则启动时拒绝 |
| 2.37.0 | `@kiro/agent` 0.66.70 | 等待操作员验证：除非操作员可选启用（见下文），否则启动时拒绝 |
| 2.37.1 | `@kiro/agent` 0.66.70 | 等待操作员验证：除非操作员可选启用（见下文），否则启动时拒绝 |
| 3.0.0 | `@kiro/agent` 0.66.70 | 等待操作员验证：除非操作员可选启用（见下文），否则启动时拒绝 |
| 3.1.0 | `@kiro/agent` 0.66.91 | 等待操作员验证：除非操作员可选启用（见下文），否则启动时拒绝 |

所有标记为待验证的版本，都会一直处于待验证状态，直到操作员检查清单
（OC1–OC19，[#1167](https://github.com/musey168/museloop/issues/1167)）在其上通过为止。
在此之前，只有配合 `kiro.v3_allow_unverified_versions` 才会被准入。
3.1.0 固定使用 `KAS_0_66_91`；每个 agent 与 helper 的渲染结果保持逐字节一致。
3.1.0 的探针是针对抓取的帮助文本测试的。没有 2.37.1 的帮助文本抓取样本，
因此它的覆盖范围是 schema 查找、待验证拒绝、可选启用准入和启动测试，
不含基于抓取帮助文本的探针用例。

默认情况下，任何其他版本都拒绝 v3；v2 不受影响。未列出的发布版本
需要先有 museloop 更新，或使用下文的操作员可选启用，之后才能在其上运行 v3。

待验证的 2.36.0–3.0.0 版本复用 2.35.1 的 v3 引擎 schema。3.1.0 换了一个引擎，
经静态审查，其面向渲染的字段与标签与之前等价，因此 museloop 渲染出相同的工具与规则。
待验证各行均基于静态审查得出，没有实际跑过对话。
待验证版本目前仍缺的，是对操作员检查清单的一次实机运行。

<a id="observed-admission-operator-only"></a>
### 观察准入（仅操作员）

观察准入只适用于临时性的 Kiro v3 helper：它们的启动路径在任务输入之前
还会检查封闭的 home 与操作员迁移标记，以及头部、工作区、`/mcp list` 和 `/tools`。
即便是开启了该设置，已安装 agent 及其他非 helper 的 v3 启动仍保持严格。

严格准入仍是默认。只有服务器 `settings.json` 中精确的 JSON 字符串 `"observed"`
才会启用观察准入。没有环境变量或启动开关；请在 `settings.json` 中设置，
或使用 `museloop config set kiro.v3_admission observed`。
其他字符串、其他类型，或该设置缺失/不可读，都保持严格准入。

```json
{ "kiro": { "v3_admission": "observed" } }
```

已列出的版本仍遵循它们原有的待验证规则。未列出的版本必须能解析为规范 ASCII 的
`MAJOR.MINOR.PATCH`（无前导零，每段最多六位数字），不低于 `2.35.1` 且低于 `4.0.0`，
并且把 `v3` 列为可接受的 `--agent-engine` 取值。museloop 会借用**同一主版本号**中
不高于该版本的最新已列出行的 schema。若该行处于待验证状态，
则还需要它自己的 `kiro.v3_allow_unverified_versions` 可选启用。
没有该可选启用时，启动会以 `kiro_v3_unverified_version` 拒绝，并点名那个待验证行。
museloop 绝不回退到更旧的已验证行，也绝不跨主版本借用。
若同一主版本号没有前驱，启动即被拒绝。

已列出的两个 3.x 行都是待验证状态，因此目前使用 kiro-cli 3.2.0 需要同时开启下面两项设置。
在操作员实机验证 3.1.0 之前，为 3.2.0 借用其 schema 需要
`kiro.v3_allow_unverified_versions` 以及观察准入：

```json
{ "kiro": { "v3_admission": "observed", "v3_allow_unverified_versions": true } }
```

每次观察准入都会带上一个 `launch_notes` 条目，以及一条服务器日志 WARNING，
写明被探测的版本和被借用 schema 的版本，必要时包含「（等待操作员验证）」字样，
以及已有的待验证版本警告与说明。持久化的 `kiro_home_prepared` 事件记录
`admission=observed`、`kiro_version` 和 `borrowed_from`。
所有既有检查仍会在任何任务之前运行：agent 头部、工作区、helper 的 home 与
迁移标记，以及来自 `/tools` 与 `/mcp list` 的精确授权/服务器核验。
被引擎拒绝的 agent 文件、多余的工具或服务器、缺失的 `museloop-mcp-server`，
或读不出的面板，都会失败关闭并拆除该 helper。

观察准入依赖 `/tools` 与 `/mcp list` 的报告。它不核验引擎包，
也无法证明未来的引擎会在如实报告预期工具的同时执行拒绝规则。
它仍然是操作员可选启用，对 kiro-cli 3.2.0 的实机检查仍待操作员完成。

| 拒绝码 | 条件与处理方式 |
|---|---|
| `kiro_v3_observed_refused` | 未列出的版本在解析、上下限、v3 能力或同主版本前驱检查上失败；请改用受支持的版本，或让某个 schema 合格，必要时开启待验证的可选启用。 |
| `kiro_v3_unsupported_version` | 严格模式下发现未列出的版本；请改用受支持的版本。 |
| `kiro_v3_unverified_version` | 已列出的版本处于待验证状态，或观察准入所借用的同主版本最新行处于待验证状态（即便更旧的行已验证），且未开启 `kiro.v3_allow_unverified_versions`；请完成操作员检查清单，或为该清单开启该可选启用。 |

实机检查的拒绝码保持不变，包括 `kiro_v3_tools_mismatch`、
`kiro_v3_mcp_not_ready`，以及下文中的 agent 身份与 home/标记拒绝。

<a id="pending-versions-operator-only"></a>
### 待验证版本（仅操作员）

标记为*等待操作员验证*的版本，其 schema 是 museloop 从已安装文件中读到的，
但尚未在实机运行中实测。默认会被拒绝（`kiro_v3_unverified_version`）。
下面的设置只为一个目的而存在：让操作员能在该版本上运行实机检查清单。
**除此之外请保持关闭。**

```json
{ "kiro": { "v3_allow_unverified_versions": true } }
```

- 它只能写在 `settings.json` 里。没有环境变量或 API 调用能设置它，
  且只有 JSON 的 `true` 才会开启。临时性设置（#1167）。
- 它只准入待验证版本，不做别的。不在表中的版本仍然被拒绝，
  而本页的其他每一项检查也都照常完整执行。
- 它准入的每次启动都会在服务器日志中留下一条警告。
  启动响应中会带一个写明版本的 `launch_notes` 条目，`museloop launch` 会打印它。

<a id="workspace-trust"></a>
### 工作区信任

只有当启动目录及其上级目录中的任何 `.kiro/` 都不含配置时，
museloop 才会传入 `--trust-workspace`。允许：`steering/`、`specs/`、`skills/` 和 `AGENTS.md`。
拒绝：`agents/`、`hooks/`、`settings/`、`workflows/`、`extensions/`、`powers/`、
任何其他条目，以及任何符号链接。你自己的 `~/.kiro` 不在检查范围内。

<a id="when-a-v3-launch-is-refused"></a>
### v3 启动被拒绝时

报错信息从不在服务器上点名具体路径（服务器可能是共享的）；服务器日志会。

| 拒绝规则 | 含义 | 修复方式 |
|---|---|---|
| `kiro_v3_unsupported_version` | kiro-cli 的版本 museloop 没有对应 schema | 改用受支持的版本，或 `--engine v2` |
| `kiro_v3_unverified_version` | 该版本已列出但尚未经操作员验证 | 在验证通过前使用 `--engine v2`（正在跑检查清单的操作员：见*待验证版本*） |
| `kiro_v3_unrestricted` | agent 或启动允许所有工具（`*`） | 限制 `allowedTools` |
| `kiro_v3_home_unsupported` | `KIRO_HOME` 指向了 `~/.kiro` 以外的位置 | 为该次启动取消该环境变量 |
| `kiro_v3_agents_dir_unsupported` | `MUSELOOP_AGENTS_DIR` 让 `museloop install` 把 Kiro agent 写到 `~/.kiro/agents` 之外，而 v3 正是从那里加载它们 | 为 `museloop-server` 和 `museloop install` 取消 `MUSELOOP_AGENTS_DIR`，然后执行 `museloop install <name> --provider kiro_cli --engine v3`；或 `--engine v2` |
| `kiro_v3_not_installed` | 该 agent 没有 agent 文件 | `museloop install <name> --provider kiro_cli --engine v3` |
| `kiro_v3_agent_unreadable` | agent 文件所在位置是无法作为文件读取的东西（目录、符号链接环、无权限） | 移除它，然后执行 `museloop install <name> --provider kiro_cli --engine v3` |
| `kiro_v3_bad_effort` | profile 的 `kiroConfig.effort` 不是 `low`、`medium` 或 `high` 这样的普通档位 | 修正 `kiroConfig.effort`，或 `--engine v2` |
| `kiro_v3_bad_cwd` | museloop 无法读取启动目录以作检查，或在启动后复查时无法读取面板区自身的目录 | 从一个已存在的目录启动 |
| `kiro_v3_invalid:<check>` | 磁盘上的 agent 文件不是 museloop 的 v3 渲染结果（v2 文件、手工编辑，或被 Kiro 自带升级器改写） | `museloop install <name> --provider kiro_cli --engine v3`；报错信息会指出 Kiro 留下的任何 `.bak` 副本 |
| `kiro_v3_workspace_config:<entry>` | 工作区的 `.kiro/`（或上级的）含有 v3 会加载的配置、museloop 不认识的条目、符号链接，或无法读取 | 移除它，改用不含它的 worktree，或 `--engine v2` |
| `kiro_v3_trust_dialog` | kiro-cli 仍然要求信任工作区，包括该对话框被拒绝后 Kiro 退出的情况 | 上报；museloop 永不回答该对话框 |
| `kiro_v3_startup_dialog` | kiro-cli 在启动时显示了 museloop 不会回答的对话框或选择器：它没有匹配模式的对话框、审批选择器，或 v2 的「Switch to V3」提示 | 上报并附截图 |
| `kiro_v3_tools_mismatch` | `/tools` 显示了授权不允许的标签或 MCP 工具、没有任何工具，或显示 museloop 读不懂的布局（如被截断的列表）；列表长到面板装不下以致无法完整读取（见 *museloop 如何读取过长的工具列表*）；`/tools` 面板未出现；启动允许所有工具；或 agent 文件已不再是 v3 通用文件，或其授权不再适配本次启动 | 重新安装；若仍然存在则上报 |
| `kiro_v3_mcp_not_ready` | `/mcp` 显示了多余的、失败的或缺失的服务器，或在 `provider_init_timeout` 已过后仍有服务器在加载（见 *museloop 等待 MCP 服务器多久*），或显示 museloop 读不懂的布局；`/mcp` 面板未出现；`/mcp` 关闭后出现对话框；或面板之后提示符没有回来 | 检查服务器能否自行启动；慢速服务器可调高 `provider_init_timeout`；然后重试 |
| `kiro_v3_mcp_not_ready`（未授权的服务器） | agent 文件配置了其授权未点名的 MCP 服务器 | `museloop install <name> --provider kiro_cli --engine v3` |

<a id="known-limitations"></a>
### 已知限制

当 `provider_init_timeout` 高于约 90 秒时，在负载很重的机器上，
一次成功的 v3 启动可能比客户端等待的时间更久：`museloop launch`，
或 supervisor 创建该 agent 时，会报告失败，而服务器却继续把 agent 启动起来。
在默认的 60 秒下，大约还有两分钟余量。

<a id="faq"></a>
### 常见问题

**我的 v2 agent 会变吗？** 不会。只有 `museloop install --engine v3`，
或声明 `engine: v3` 的 profile 才会写出通用文件；其他每一次安装都与从前逐字节一致。

**在 v3 上我还能用 `hooks`、`toolsSettings` 或 `toolAliases` 吗？** 目前不行：
museloop 会拒绝为 v3 安装这类 profile，而不是近似实现。

**在 v3 上 museloop 会回答 Kiro 的审批提示吗？** 不会。它只会读成在等待回答，
由你或 supervisor 来处理。

<a id="ephemeral-helpers-on-v3"></a>
### v3 上的临时 helper

> **状态：预览中，等待操作员检查清单。** 与 v3 本身一样，Kiro helper 已经
> 构建完成并有单元测试，但只有当某个 kiro-cli 版本的第二阶段操作员检查通过时，
> museloop 才会声称支持它们。

**为什么重要。** 临时 helper 是另一个 agent 用 `create_ephemeral_agent` 创建的
短命 agent（见[临时 agent](ephemeral-agents.md#kiro-helper)）。
Kiro helper 必须恰好拿到创建者授予它的工具，而不能从你自己的 Kiro 环境中拿到任何东西：
不要你的 agent、设置、hooks 或 MCP 服务器，也不要 Kiro 本会从 `~/.kiro` 复制出来的
powers 或密钥库。因此每个 helper 都在 v3 上运行，用的是 museloop 为那一次启动
临时创建、事后删除的 Kiro home，museloop 从不改动 `~/.kiro` 中的任何东西。

<a id="quick-start-helper"></a>
#### 快速开始

```json
{ "ephemeral": { "enabled": true, "allowed_providers": ["claude_code", "kiro_cli"] } }
```

在 `settings.json` 的 `ephemeral.allowed_providers` 中加入 `kiro_cli`
（它默认从不开启）。创建者随后在其 spec 中请求 `"provider": "kiro_cli"`。
不需要指定引擎：helper 一律在 v3 上运行。你需要 museloop 服务器 `PATH` 上
存在[受支持表](#支持的-kiro-cli-版本)中的某个 kiro-cli 版本。

<a id="what-museloop-checks-helper"></a>
#### museloop 检查什么

在分配任何资源之前：
- 引擎是 v3（显式的 `v2` 会被拒绝），且 kiro-cli 版本受支持；
- Kiro 不会把 `~/.kiro` 中的任何东西复制进 helper 的 home
  （museloop 只检查那里是否存在文件，绝不打开它们）；
- kiro-cli 解析为绝对路径，没有 `KIRO_HOME` 被转发，
  且 museloop home 是 Kiro 会接受作为 `KIRO_HOME` 的路径；
- 启动目录通过[工作区检查](#工作区信任)，且不是你的 home 目录
  （也不在某个本身是 git 仓库的 home 目录内）。

在窗口打开之前，museloop 构建 helper 的 home，并用与 `museloop install --engine v3`
相同的校验器检查它的两个 agent 文件。kiro-cli 启动之后、任何任务之前，
它检查头部、再次执行工作区检查、确认 Kiro 的副本没有生效
（占位符与你的 `~/.kiro` 标记均未变化），并把 `/tools` 与 `/mcp list`
约束到 helper 自己的文件。

<a id="when-a-helper-is-refused"></a>
#### helper 被拒绝时

报错信息从不在服务器上点名具体路径；服务器日志会。下表覆盖 helper 自身的拒绝。
上文的 [v3 表格](#v3-启动被拒绝时)同样适用，
只是 helper 永远不会被告知改用引擎 `v2`：下表中的版本与包装器相关行取代那些行。

| 拒绝规则 | 含义 | 修复方式 |
|---|---|---|
| `kiro_ephemeral_engine:v2` | 请求指定了引擎 `v2`；helper 只在 v3 上运行 | 省略引擎，或传 `v3` |
| `kiro_v3_global_home:secrets` | 你有一个 Kiro 密钥库（`~/.kiro/secrets.json`）尚未被 Kiro 标记为已迁移，因此 Kiro 会把它复制进 helper 的 home | 改用 Claude Code 或 Codex 的 helper，或用已安装的 Kiro agent；museloop 不会为了改变这一点去动 `~/.kiro` |
| `kiro_v3_global_home:powers` | museloop 服务器以某个能列出无权限文件夹的用户身份运行（root，或某种 ACL），因此 museloop 无法阻止 Kiro 复制你的 powers | 把 museloop 服务器以没有这类 ACL 的普通用户身份运行 |
| `kiro_v3_global_home:unknown` | museloop 服务器没有绝对的 `HOME` | 启动服务器时设置 `HOME` |
| `kiro_v3_global_home:changed` | kiro-cli 启动后，helper 的 powers 占位符发生了变化，或 `~/.kiro` 中某个 Kiro 迁移标记出现或消失：Kiro 的旧版复制可能生效了 | 没有发送任何内容，home 已被删除；请上报，并附上你的 kiro-cli 版本 |
| `kiro_v3_workspace_config:home` | 启动目录是你的 home 目录，或位于某个本身是 git 仓库的 home 目录内 | 从一个仓库目录启动，或改用 worktree |
| `kiro_v3_unverified_version` | 该 kiro-cli 版本已列出但尚未经操作员验证 | 改用已验证的 kiro-cli 版本；正在跑检查清单的操作员可以可选启用（见[待验证版本](#待验证版本仅操作员)） |
| `kiro_v3_unsupported_version` | kiro-cli 的版本 museloop 没有对应 schema | 改用[受支持的 kiro-cli 版本](#支持的-kiro-cli-版本) |
| `unsupported_capability` | 服务器 `PATH` 上的 kiro-cli 没有列出 helper 需要的某个开关（`--trust-workspace`，或被要求时的 `--model` 或 `--effort`），或没有把 `v3` 列为可接受的 `--agent-engine` 取值 | 改用[受支持的 kiro-cli 版本](#支持的-kiro-cli-版本) |
| `missing_executable` | 探针无法执行解析出的 kiro-cli | 检查 kiro-cli 是否已安装，且对服务器所属用户可执行 |
| `timeout` | kiro-cli 的能力探针在启动 worker 之前就超时了；这与 handoff worker 的超时是两回事 | 检查 `kiro-cli --help`、`chat --help` 和 `--version` 是否能迅速返回 |
| `malformed_output` | kiro-cli 返回了能力探针无法识别的输出 | 改用[受支持的 kiro-cli 版本](#支持的-kiro-cli-版本)，或上报探针失败 |
| `kiro_home_invalid:ignored` | Kiro 会忽略 helper 的 `KIRO_HOME` 而使用 `~/.kiro`：服务器的 `HOME` 就是 helper 的 Kiro home（museloop home 下的 `ephemeral/kiro/<id>` 或 `ephemeral/kiro-probe`），或位于其内部 | 设置 `HOME` 或 `MUSELOOP_HOME_DIR`，使 `HOME` 不在 `$MUSELOOP_HOME_DIR/ephemeral/` 之下 |
| `kiro_home_invalid:forwarded` | 启动在 `env_vars` 中转发了自己的 `KIRO_HOME` | 不要转发 `KIRO_HOME`；每个 helper 都有自己的 |
| `kiro_home_invalid:unsafe_path` | 在 herdr 上，museloop home 路径中含有 herdr 无法传给面板区的字符 | museloop home 路径只用字母、数字和 `-_./` |
| `kiro_home_invalid:exists` | helper 的 home 路径上已经有东西 | 移除它；museloop 绝不删除不是自己创建的东西 |
| `kiro_home_invalid:root`, `:create`, `:write`, `:seal` | helper 的 home 或其上级文件夹不安全（是链接、不归你所有）或无法写入 | 检查 museloop home 的权限与剩余空间 |
| `kiro_home_invalid:probe` | 探针 home `ephemeral/kiro-probe` 里有着 museloop 之外的东西 | 移除 `ephemeral/kiro-probe`（见常见问题） |
| `kiro_home_invalid:modified` | helper 的 home 在准备之后与启动之间，或在 kiro-cli 启动之后发生了变化 | 上报；有别的东西在往那里写 |
| `kiro_cli_unresolved` | 服务器 `PATH` 上没有可用的 kiro-cli：缺失、可被组或其他用户写入，或所在文件夹路径中含有 `=`（`/usr/bin/env` 会把它读成变量名） | 为服务器所属用户安装 kiro-cli，且路径中不含 `=` |
| `kiro_agent_invalid:tools` | helper 的工具中包含五个工具原子之外的东西 | 只请求工具原子 |
| `kiro_agent_invalid:mcp`, `:shape`, `:unreadable`, `:name` | helper 的 agent 文件没有单独以绝对命令点名 `museloop-mcp-server`，带有额外字段，或无法读回；或 helper 的名字不是普通文件名 | 上报 |
| `kiro_v3_invalid:<check>` | helper 的 agent 文件或其 `museloop-null` 默认项未通过 museloop 的 v3 校验器 | 上报，并写明具体检查项 |

<a id="faq-helper"></a>
#### 常见问题

**helper 会改动我的 `~/.kiro` 吗？** 不会。museloop 只检查那里是否存在四个路径
（`powers`、`secrets.json`、`.powers-migrated`、`.secrets-migrated`）。
它绝不会打开、列出、创建或修改 `~/.kiro` 下的任何东西。
如果 Kiro 自己在 helper 启动期间改动了某个标记，helper 会在任何任务之前被拒绝。

**为什么我的 helper 因为密钥库被拒绝？** Kiro 会把尚未标记为已迁移的密钥库
复制到每一个其他 Kiro home 里，并且它的日志字符串把该密钥库与 MCP 登录状态关联起来。
museloop 无法在不修改 `~/.kiro` 的前提下阻止这次复制，而它不会这么做。

**helper 能看到我的 Kiro agent 或 MCP 服务器吗？** 不能。它的 Kiro home 只有
它自己的 agent 文件、`museloop-null` 默认项和设置种子，
它唯一的 MCP 服务器是 `museloop-mcp-server`。
在你 home 目录中启动的 helper 会被拒绝，因为在那里 Kiro 会把 `~/.kiro`
当作工作区配置加载。

**我删不掉旧的 museloop home：「Permission denied」。** 每个 helper home 和探针 home
里都有一个权限为 0000 的空文件夹，在 macOS 上 `rm -rf` 进不去。
请先执行 `chmod -R u+rwx <该文件夹>`，再删除它。
museloop 在释放时会自行删除 helper home。

**这是操作系统沙箱吗？** 不是。带 `execute_bash` 的 helper 以你的身份运行，
可以改动自己的文件。museloop 在释放时会记录其文件或你的 `~/.kiro` 标记是否发生变化。

<a id="features"></a>
## 功能

<a id="status-detection"></a>
### 状态检测

Kiro CLI provider 通过分析去除 ANSI 码后的输出来判断终端状态：

- **IDLE**：可见 agent 提示符（旧版 `[profile_name] >` 或新版 TUI 的 `ask a question, or describe a task`），且没有响应内容
- **PROCESSING**：输出中没有找到空闲提示符（agent 正在生成响应）
- **COMPLETED**：出现绿色箭头（`>`）响应标记（旧版）或 `▸ Credits:` 标记（TUI），且其后有空闲提示符
- **WAITING_USER_ANSWER**：可见权限提示（`Allow this action? [y/n/t]:`）
- **ERROR**：出现已知错误指示：`"Kiro is having trouble responding right now"`，以及 Kiro CLI 3.5.0 的限流、用量超限、模型不可用、登录过期和响应流失败文本（`kiro_cli.py` 中的 `ERROR_INDICATORS`）。匹配采用整个缓冲区的子串，因此引用了这些文本的回答也会被读成 ERROR。

状态检测优先级：无提示符 → PROCESSING → ERROR → WAITING_USER_ANSWER → COMPLETED → IDLE。

provider 的全部状态检测与消息提取都同时支持旧版 UI 的提示符格式和新版 TUI 格式。

<a id="dynamic-prompt-pattern"></a>
### 动态提示符模式

provider 支持两种提示符格式：

**旧版 UI**（配合 `--legacy-ui` 开关使用）：

```
[developer] >          # Basic prompt
[developer] !>         # Prompt with pending changes
[developer] 50% >      # Prompt with progress indicator
[developer] λ >        # Prompt with lambda symbol
[developer] 50% λ >    # Combined progress and lambda
```

模式：`\[{agent_profile}\]\s*(?:\d+%\s*)?(?:\u03bb\s*)?!?>\s*`

**新版 TUI**（最新 Kiro CLI 的默认形式）：

```
code_supervisor · claude-opus-4.6-1m · ◔ 1%
 ask a question, or describe a task ↵
```

新版 TUI 的空闲状态通过 `ask a question, or describe a task` 模式检测，
完成状态通过 `▸ Credits:` 标记后接空闲提示符来检测。
provider 默认以 TUI 模式启动，并自动检测当前生效的是哪种格式。

<a id="message-extraction"></a>
### 消息提取

provider 采用双路径提取策略：

**旧版模式**（绿色箭头标记）：
1. 从输出中剥离 ANSI 码
2. 找出所有绿色箭头（`>`）标记（响应开始）
3. 取最后一个
4. 找出其后下一个空闲提示符（响应结束）
5. 提取并清理两者之间的文本

**TUI 模式**（分隔线 + Credits 标记）：
1. 找出最后一行 `▸ Credits:`（响应结束标记）
2. 找出 Credits 之前最后一条分隔线（`────`）（响应开始区域）
3. 提取分隔线与 Credits 之间的文本
4. 跳过第一段（用户消息回显）
5. 清理其余文本（ANSI、转义序列、控制字符）

provider 先尝试旧版提取；若找不到绿色箭头，则回退到 TUI 提取。
这与 `--legacy-ui` 包装脚本向后兼容。

<a id="permission-prompts"></a>
### 权限提示

Kiro CLI 会为敏感操作（文件编辑、命令执行）显示 `Allow this action? [y/n/t]:` 提示。
provider 把它们检测为 `WAITING_USER_ANSWER` 状态。
在 v2 引擎上，Kiro CLI 不显示工作区信任对话框。在 v3 上可能出现：
museloop 只在工作区检查通过后才传入 `--trust-workspace`，
永不回答该对话框，并在其出现时以 `kiro_v3_trust_dialog` 拒绝启动
（见[工作区信任](#工作区信任)）。

<a id="tool-restrictions"></a>
### 工具限制

`museloop install --provider kiro_cli` 会把 profile 解析后的 `allowedTools` 两次写入 agent JSON：
一次作为 `allowedTools`（Kiro 的「免提示执行」清单），
另一次翻译成 Kiro 自己的工具名写作 `tools`，后者才是 agent 实际可用的全部工具。
museloop 启动时传 `--trust-all-tools`，因此 `allowedTools` 并不限制什么，
真正限制的是 `tools`。一个受限的 `code_supervisor` 拿到 `read`、`glob`、`grep`、`knowledge`
和 `@museloop-mcp-server`，且没有可调用的 shell；`@builtin` 会变成无害的外壳
（`goal`、`introspect`、`todo_list`），因为在 Kiro 中裸写 `@builtin` 意味着所有内置工具，
shell 也在内。`subagent` 和 `use_aws` 跟随 `execute_bash`，`code` 跟随 `fs_write`，
`knowledge` 跟随 `fs_read`。无限制策略会写入 `tools: ["*"]`；
自带 `tools` 清单的 profile 则保留自己的清单。

强制在安装时生效：修改 profile 的策略要到下一次 `museloop install` 才生效，
启动时的 `--allowed-tools` 或角色覆盖不会改变已安装的 agent。
在 museloop 写出 `tools` 之前安装的 profile 仍然带着 `["*"]`；
`museloop launch` 与服务器在发现它时会给出警告，
并在重新安装之前把该终端视为无限制。参见 [工具限制](tool-restrictions.md)。

旧版策略检查保留 `/` 与 `\` 到 `__` 的文件名映射，
并在读取前同时解析 agent 目录与目标。目标必须位于该目录之下：
一个指向外部的符号链接，或指向该目录自身的链接，会报错，
而不会被当作缺失的策略处理。指向 agent 目录内文件的符号链接，
以及本身是符号链接的 agent 目录，仍然受支持。
这些策略路径拒绝在创建会话、创建终端和运行步骤的请求中返回 HTTP 400；
会话或终端不存在时仍返回 HTTP 404。

<a id="configuration"></a>
## 配置

<a id="agent-profile-required"></a>
### Agent Profile（必填）

Kiro CLI 始终需要 agent profile。museloop 通过以下方式传入：

```
kiro-cli chat --agent {profile_name}
```

profile 名称决定了用于状态检测的提示符模式。内置 profile 包括 `developer` 和 `reviewer`。

<a id="launch-command"></a>
### 启动命令

provider 使用 kiro-cli 的默认界面启动。在 v2 引擎上命令为：

```
kiro-cli chat --agent-engine v2 --trust-all-tools [--model m] --agent developer
```

`--trust-all-tools` 总是会被传入，因此 Kiro 的审批提示不会阻塞 assign 与
handoff；真正限制 agent 的是 agent 文件中的 `tools` 清单
（见[工具限制](#工具限制)）。`--model` 来自 profile 的 `model`（若已设置）。
v3 的命令见 [museloop 检查什么](#museloop-检查什么)。

provider 会自动检测终端处于旧版还是 TUI 模式，并使用相应的检测模式，
因此两套模式都继续受支持（包装脚本仍可能把终端置于旧版模式）。

**museloop 自己从不传 `--legacy-ui`，超时后也不会用旧版 UI 重试。**
该开关与 `--agent-engine=v2` 互斥——kiro-cli 会以
`Conflicting options: --legacy-ui cannot be used with --agent-engine=v2` 退出——
而单独使用它会隐式选择 **v1 引擎，v1 引擎不向模型暴露任何 MCP 工具**。
由于 museloop 的编排接口（`assign`、`handoff`、`report_outcome` 等）
完全通过 MCP 交付，v1 启动会得到一个干净启动却完全无法编排的 agent。
这个失败是静默的：MCP 服务器照常启动并记录 `✓ museloop-mcp-server loaded`，
而它的每一个工具都不在 agent 的工具清单里。因此启动超时只会上报，而不会重试。

<a id="implementation-notes"></a>
## 实现说明

- **ANSI 剥离**：所有模式匹配都在剥离 ANSI 后的输出上进行，以保证可靠
- **绿色箭头模式**：`^>\s*` 匹配 agent 响应的开始（剥离 ANSI 之后）
- **通用提示符模式**：`\x1b\[38;5;13m>\s*\x1b\[39m\s*$` 匹配原始输出中紫色的提示符（用于日志监控）
- **错误检测**：检查 `ERROR_INDICATORS` 中已知的错误字符串，例如 `"Kiro is having trouble responding right now"` 和 `"Too many requests have been sent recently, please wait and try again later"`
- **多格式清理**：提取过程剥离 ANSI 码、转义序列和控制字符
- **退出命令**：通过 `POST /terminals/{terminal_id}/exit` 发送 `/exit`

<a id="status-values"></a>
### 状态值

- `TerminalStatus.IDLE`：可以接受输入
- `TerminalStatus.PROCESSING`：正在处理任务
- `TerminalStatus.WAITING_USER_ANSWER`：等待权限确认
- `TerminalStatus.COMPLETED`：任务完成
- `TerminalStatus.ERROR`：发生错误

<a id="end-to-end-testing"></a>
## 端到端测试

E2E 测试套件验证 Kiro CLI 的 handoff、assign 和 send_message 流程。

<a id="running-kiro-cli-e2e-tests"></a>
### 运行 Kiro CLI E2E 测试

```bash
# Start museloop server
uv run museloop-server

# Run all Kiro CLI E2E tests
uv run pytest -m e2e test/e2e/ -v -k kiro_cli

# Run specific test types
uv run pytest -m e2e test/e2e/test_handoff.py -v -k kiro_cli
uv run pytest -m e2e test/e2e/test_assign.py -v -k kiro_cli
uv run pytest -m e2e test/e2e/test_send_message.py -v -k kiro_cli
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py -v -k KiroCli -o "addopts="
```

<a id="troubleshooting"></a>
## 故障排查

<a id="common-issues"></a>
### 常见问题

1. **「Agent profile required」错误**：
   - 没有 agent profile 时 Kiro CLI 无法启动
   - 启动时务必指定 `--agents`：`museloop launch --agents developer --provider kiro_cli`

2. **权限提示阻塞**：
   - Kiro CLI 会为操作显示 `[y/n/t]` 提示
   - provider 把它们检测为 `WAITING_USER_ANSWER`
   - 在多 agent 流程中，必须由 supervisor 或用户来处理这些提示

3. **鉴权问题**：
   ```bash
   # Verify AWS credentials
   aws sts get-caller-identity
   # Set credentials via environment
   export AWS_ACCESS_KEY_ID=...
   export AWS_SECRET_ACCESS_KEY=...
   export AWS_DEFAULT_REGION=...
   ```

4. **提示符模式不匹配**：
   - provider 同时支持旧版（`[name] >`）和新版 TUI（`ask a question, or describe a task`）格式
   - TUI 模式是默认；provider 会自动检测当前生效的是哪种格式
   - 可用以下方式检查：`kiro-cli chat --agent your_profile`
   - **不要**用包装脚本加 `--legacy-ui` 来绕过检测问题：它会把 kiro 降到 v1 引擎，
     而 v1 不提供任何 MCP 工具，agent 会正常启动却无法 `assign`/`handoff`/`report_outcome`

5. **仅有 JSON 的 Agent Profile（由 AIM 安装）**：
   - 通过 AIM（Agent Install Manager）安装的 agent 可能只有 `.json` profile
     （例如 `~/.kiro/agents/librarian/agent-spec.json`）
   - museloop 的 `load_agent_profile()` 主要扫描 `.md` 文件
   - 如果找不到该 agent，museloop 会优雅回退——kiro-cli 原生解析 `.json` profile
   - 作为变通办法，可以在 `.json` profile 旁创建一个空的 `.md` 文件

6. **agent 报告 MCP 工具「No Such Tool」**：
   - 症状：启动日志显示 `✓ museloop-mcp-server loaded in N s`，但 agent 说自己没有 `assign`/`handoff`/`report_outcome` 工具
   - 原因：会话运行在 **v1 agent 引擎** 上，它不暴露 MCP 工具。
     几乎总是因为 `--legacy-ui` 进入了命令行（它意味着 v1），例如经由包装脚本
   - 检查：在会话内执行 `kiro-cli mcp list`——`museloop-mcp-server` 不会出现在已启用的服务器列表中
   - 修复：移除 `--legacy-ui`；museloop 自己会固定加上 `--agent-engine v2`

7. **「Kiro agent '<name>' was not found」或「Kiro started agent 'kiro_default' instead of '<name>'」**：
   - kiro-cli 不会拒绝一个它无法加载的 `--agent`。它会打印 `agent "<name>" not found, using "kiro_default"`
     并启动它内置的默认 agent，该 agent 拥有全部内置工具（shell、write、`use_aws`）。
     museloop 会拒绝这样的启动（#1074）。
   - 启动前，museloop 会在 `<工作目录>/.kiro/agents/`、`museloop install` 写入的目录
     （除非设置了 `MUSELOOP_AGENTS_DIR`，否则是 `~/.kiro/agents/`）、`~/.kiro/agents/`，
     以及 `KIRO_HOME` 为绝对路径时的 `$KIRO_HOME/agents/`
     （取自启动环境、会话环境或服务器环境）中查找该 agent。
     以下任一种都算命中：一个 `<name>.json`、一个含 JSON spec 的 `<name>/` 目录
     （即上面的 AIM 布局），或 spec 的 `name` 为 `<name>`。
     若一个都没找到，创建会在任何终端存在之前以 `400` 失败。
     报错信息给出补救办法；museloop 搜索过的目录记录在服务器日志里，不在响应里。
     只有 JSON spec 算数：kiro-cli 不加载 `.md` agent 文件，
     因此只以 `<name>.md` 形式存在的 agent 会被以 `agent_not_found` 拒绝，
     直到为 `kiro_cli` 正确安装它为止。
     工作区就是该次启动自身的工作目录，而不是它的上级目录（kiro-cli 同样不会向上查找），
     因此同一个 profile 可能在一个目录下通过、在另一个目录下被拒绝；
     服务器日志会为每次被拒的启动列出搜索过的目录，包括启动目录。
   - 只有当 `museloop install` 的目录是 `~/.kiro/agents/` 或 `$KIRO_HOME/agents/` 时，
     kiro-cli 自身才会读取它。若在服务器环境*启动之前*设置了 `MUSELOOP_AGENTS_DIR`，
     一次启动会通过上述检查，随后在下面的头部检查处被拒——
     此时 kiro-cli 已经启动。`museloop-server --agents-dir` 则不同：
     它在 `museloop install` 自身的目录已由默认值绑定之后才设置 `MUSELOOP_AGENTS_DIR`，
     因此上述检查根本不会搜索它，这类启动会被早早地以 `agent_not_found` 拒绝——
     下文 `museloop install` 的补救办法对这种情况无效。
   - kiro-cli 启动之后、任何任务被键入之前，屏幕上的每一行 TUI 头部
     （左边缘形如 `<agent> · <model> · ◔ N%` 的行，模型与仪表之间最多还有三段短列，
     例如 `<agent> · <model> · thinking · low · ◔ N%` 中的 effort 与思考设置）
     都必须点名该 agent，且屏幕不得显示 kiro-cli 针对该 agent 的回退提示
     （v2 上是 `agent "<name>" not found, using "kiro_default"`；
     v3 上在 `not found` 之后是 `… using "default"`、`needs upgrading for this agent engine`
     或 `has an invalid config`），无论头部显示的是什么。
     点名另一个 agent 的提示本身不会导致拒绝。
     若任何一行头部点名了另一个 agent，或一行头部都读不到，
     或显示了所请求 agent 的提示，就不会键入任何任务，
     museloop 会关闭该终端的窗口——若无法确认关闭，则改为拒绝向其输入。
     同步创建会以 `400` 失败。延迟创建（assign、handoff，
     或带任务的 `museloop launch --headless`）会把失败记录在终端上，
     于是 `GET /terminals/{id}` 读到 `ERROR`，
     并关闭窗口（或按上文拒绝输入），即使该终端没有调用方、
     且其记录被保留给外部所有者。
     kiro-cli 无法解析的 agent 文件到此为止；请运行 `kiro-cli agent list` 并查找 `Error:` 行。
     agent 名被省略（`…`）或被折行的头部（例如面板区过窄或名字过长）
     不算点名任何 agent：它会被重新读取，然后以 `header_not_found` 拒绝。
     停留在 Kiro 计划模式的面板区同样如此——它的头部显示 `Plan · <model>` 而非 agent 名——
     只是会以 `identity_mismatch` 拒绝。
   - 头部证明的是 agent 的*名字*，而不是运行的是它的哪一个定义。
     启动目录中的 `.kiro/agents/<name>.json` 优先于已安装的那份
     （kiro-cli 会打印 `WARNING: Agent conflict for <name>. Using workspace version.`），
     因此一次通过检查的启动可能运行着比已安装 profile 拥有更多工具的工作区定义。
     为受限启动拒绝这种情形被记录为后续待办。
   - 只有在 museloop 记录下头部检查通过之后，Kiro 终端才会接受键入的输入。
     `GET /terminals/{id}`、`GET /sessions/{name}` 和 `GET /sessions/{name}/terminals`
     把该记录报告为 `identity_verified`：检查通过前为 `false`，通过后为 `true`
     （同步启动的创建响应读作 `true`，仍在检查中的延迟创建读作 `false`）；
     其他 provider 以及 museloop 开始记录之前创建的 Kiro 终端为 `null`。
     客户端在决定把工作发到哪里时，应当跳过读作 `false` 的 Kiro 终端，
     无论其 `status` 是什么。在检查通过前，
     `POST /terminals/{id}/input`、`/key` 和 `/exit`
     以及 `museloop session send <session> <message> --terminal <id>` 都会以 `409` 拒绝，
     收件箱投递也不会向其输入：排队消息会等待终端启动完成，
     检查通过后再投递。终端仍在启动时的拒绝是临时性的
     （`has not passed its Kiro identity check yet`）。
     Web 终端（`/terminals/{id}/ws`）同样会丢弃所附面板区自身的按键，
     检查通过后即可输入，无需重连；连接到运行时已被回收的面板区则直接被拒绝。
     **但 `/ws` 是它所连接整个会话的完整 tmux（或 herdr）客户端**——
     它的前缀键、鼠标或 tmux 命令提示符仍可切换到并输入该会话中的另一个面板区，
     包括未通过验证的那个。这对本检查来说并不新鲜
     （此前 `/ws` 也没有这样的闸门）；
     它被记录为后续待办：把 web 终端限定为只访问它所连接的那个面板区。
     若启动在未留下记录的情况下结束——头部被拒、启动在读取头部前就超时
     （比如 MCP 服务器很慢），或 `museloop-server` 在启动过程中重启——
     窗口会按上文关闭，输入仍被拒绝，
     且 `GET /terminals/{id}` 中的失败信息带有 `untrusted_runtime: true`。
     把 web 终端连接到这样的终端上，会在其窗口关闭后被拒绝。
     请删除该终端并重新启动。
     在本次检查之前由 museloop 版本启动的 Kiro 终端不带记录，也不会被重新验证：
     它们在升级后仍继续接受输入，除非带有启动失败。
     若其初始消息在 `museloop-server` 为升级而重启时尚未送达，
     它会保留窗口，但那次重启记录了失败，因此向其输入会被拒绝。
     请重新启动它们以获得这项检查。
   - 修复：`museloop install <name> --provider kiro_cli`，然后重试。
     Kiro 的内置 agent（`kiro_default`、`kiro_planner`，
     以及 kiro-cli 2.35 以 `kiro_guide` 形式发布的 `kiro_help`）没有 agent 文件，
     因此无法通过 museloop 启动。
     v3 引擎的回退 agent（其头部显示为 `Default`、其提示中名为 `default`）
     与 `kiro_default` 一样被拒绝，即使按名字请求、即使存在同名的 agent 文件（#1167）。
     在 Kiro 上使用 `museloop launch --memory` 同样需要
     `museloop install memory_manager --provider kiro_cli`；否则响应会把该 sidecar 报告为 `refused`。

<a id="kiro-cli-211-notes"></a>
## kiro-cli 2.11+ 说明

从 kiro-cli 2.11 开始，TUI 改变了接受粘贴输入的方式，也改变了处理中指示器的渲染。
museloop 的 kiro_cli provider 应对了这些变化：

- **粘贴提交**：kiro 2.11 在一次带括号的粘贴之后需要**两次**回车键才能提交消息
  （第一次回车结束粘贴，第二次才提交）。provider 设置 `paste_enter_count = 2`
  和 `paste_submit_delay = 1.0s`。更旧的 kiro 版本单次回车即提交。
- **处理中指示器**：kiro 2.11 用 `"Thinking..."` 取代了 `"Kiro is working"`
  （可带可选的 `"(esc to cancel)"` 后缀）。provider 在 `TUI_PROCESSING_PATTERN` 中
  匹配这两种变体。
- **空闲占位符始终可见**：`"ask a question or describe a task"` 占位文本在处理过程中
  仍留在原始缓冲区里。provider 在 `get_status()` 中的第 6 项检查要求存在一个带边框的
  响应框（两个分隔线 + 中间至少 2 行内容），才把单纯的空闲提示符匹配视为 COMPLETED——
  否则 worker 会在任务发出后几秒内就被拆掉。
- **转轮动画淹没事件总线**：kiro 2.11 的 TUI 在 agent 思考时大约每秒重绘 10 次盲文转轮
  （`⠋⠙⠹⠸⠼⠴⠦⠧`）。每次重绘都是一次独立的 FIFO 写入。
  若不做合并，这会在每轮对话中产生成千上万条 `terminal.{id}.output` 事件——
  足以撑爆共享异步队列，连同动画噪声一起丢掉 worker 真实的状态转换。
  museloop 的 FIFO 读取器把 50ms 窗口内到达的数据块合并成一次发布（`_COALESCE_WINDOW`），
  在突发期间把发布频率降低约 20 倍。消费者看到的字节与顺序不变，
  变的只是事件边界。如果在较新的 kiro 版本上 handoff/assign 开始卡住，
  请检查动画帧率是否超出了 50ms 能吸收的范围。

如果你升级了 kiro-cli 而 handoff 停止工作（worker 被过早杀死，
或任务停留在输入框里未送出），请检查新版本中粘贴提交行为
或处理中指示器文本是否发生了变化，并相应更新 provider 的常量。

<a id="agent-plugin-mcp-working-directory"></a>
### Agent-plugin 的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（已对照厂商自己的 MCP 文档核实，2026-09-16），
因此 museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动服务器，
以携带 agent plugin 声明的 `cwd`。`exec` 取代 shell，环境变量照样传递，
且参数边界得以保留，因为每个参数仍是独立的 argv 元素。
在没有 `/bin/sh` 的主机上，这样的服务器会被以 `mcp.cwd_unsupported` 跳过，
而不是在错误的目录中启动。
完整的按 provider 列表见 [Agent Plugins](agent-plugins.md)。
