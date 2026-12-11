# OpenCode CLI Provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

> ⚠️ **实验性。** 多 agent 编排（`assign` / `send_message` 回传给主管）现在使用一套临时的、OpenCode 专用的收件箱轮询兜底逻辑来应对 [#203](https://github.com/musey168/museloop/issues/203)。这避免了 OpenCode TUI 稳定下来之后待处理的主管收件箱消息被卡住，但在 [#115](https://github.com/musey168/museloop/pull/115) 用单一协调器替换即时路径和看门狗路径之前，投递仍未完全统一。

## 概览

OpenCode CLI provider 让 museloop 能够与 **OpenCode** 协作——一个自带原生 agent 系统的终端 AI 助手。OpenCode 用带 YAML frontmatter 的 Markdown 文件作为它的 agent 格式——与 museloop 自己的 profile 格式几乎完全一致——因此这次集成格外干净。

## 前置条件

1. **OpenCode 二进制** —— OpenCode v1.x 或 v2.x，且带 Mini 接口（已用 v2.2.3 验证）。安装 v2：
   ```bash
   npm install -g @opencode/cli
   opencode --version
   opencode mini --help
   ```
   已有的 v1 安装仍然受支持：
   ```bash
   npm install -g opencode-ai
   # or
   curl -fsSL https://opencode.ai/install | bash
   ```
2. **Node.js 18+** —— OpenCode 的插件系统要求
3. **tmux 3.3+** —— museloop 做 terminal 管理的要求
4. **API 凭证** —— 按 [OpenCode 的鉴权文档](https://opencode.ai/docs/auth)配置你希望 OpenCode 使用的模型 provider（Anthropic、OpenAI 等）

### 首次启动延迟

在**第一次**针对全新的 museloop 配置目录（`~/.aws/opencode/`）启动时，OpenCode 会执行 `npm install @opencode-ai/plugin`——大约 57 MB 的依赖，安装需要 **5–30 秒**。在安装完成之前 TUI 会显示为空白。这是预期行为；museloop 的 120 秒初始化超时已自动覆盖这段时间。

后续启动大约 2 秒完成。

### CLI 世代

museloop 在启动 worker 前会检查 `opencode --version` 和交互界面的帮助信息。未知的主版本号、探测失败、缺少必需标志，都会以诊断信息的形式让初始化失败，而不是超时。

| 世代 | 启动方式 | 终端协议 |
|---|---|---|
| v1.x | `opencode --agent developer [--model provider/model]` | 全屏 TUI，`ctrl+p commands`，`▣` 轮次摘要 |
| v2.x | `opencode mini --standalone --agent developer [--model provider/model]` | 可回滚的 Mini，`ctrl+p menu`，纯文本的 agent/模型/耗时摘要 |

v2 的根命令**不**接受 `--agent` 或 `--model`。Mini 必须同时提供这两个标志和 `--standalone`。必须使用私有 server，这样 MCP 子进程才能继承该 worker 的 `MUSELOOP_TERMINAL_ID` 和受管配置，而不是继承自另一个 terminal 的后台服务环境。

两个世代都使用已安装的 Markdown profile 和 museloop 的 `~/.aws/opencode/opencode.json`。OpenCode v2 的兼容加载器会把 v1 的 frontmatter 权限、按 agent 的工具开关和 MCP 声明翻译成它自己的原生 schema。museloop 不会迁移或覆盖用户的个人配置与凭证。V2 会收到一个只作用于 CLI UI 的环境变量叠加，用于开启底栏和轮次摘要、修正相关键位绑定、隐藏推理/工具转录以便可靠地提取结果。它不会自动批准权限。

## 快速上手

### 1. 安装 agent profile

```bash
# Built-in profiles
museloop install code_supervisor --provider opencode_cli
museloop install developer --provider opencode_cli
museloop install reviewer --provider opencode_cli

# Custom or example profiles
museloop install examples/assign/data_analyst.md --provider opencode_cli
museloop install examples/assign/report_generator.md --provider opencode_cli
```

### 2. 启动 museloop 服务端

```bash
uv run museloop-server
```

### 3. 启动一个 agent

```bash
# Standard launch — shows tool summary and asks for confirmation
museloop launch --agents developer --provider opencode_cli

# Skip museloop's launch-time confirmation prompt (tool restrictions still enforced)
museloop launch --agents developer --provider opencode_cli --auto-approve

# Specify model override
museloop launch --agents developer --provider opencode_cli --model anthropic/claude-sonnet-4-6

# Unrestricted access — install the profile with allowedTools: ["*"] first.
# `museloop launch --yolo` is a no-op on opencode_cli (see Known Limitations).
museloop install developer --provider opencode_cli   # profile must have allowedTools: ["*"]
museloop launch --agents developer --provider opencode_cli
```

通过 HTTP API：

```bash
curl -X POST "http://localhost:9889/sessions?provider=opencode_cli&agent_profile=developer"
```

## 配置隔离

museloop 运行 OpenCode 时，`OPENCODE_CONFIG_DIR` 和 `OPENCODE_CONFIG` 都指向 `~/.aws/opencode/`，它与用户的个人 OpenCode 配置 `~/.config/opencode/` 相互分离。这意味着：

- museloop 安装的 agent 会出现在 OpenCode 的 agent 选择器里，与内置的那些并列
- museloop 的 MCP 接线（`opencode.json`）绝不会碰到用户的个人配置
- 在 `museloop launch` 与个人 `opencode` 使用之间切换是安全的——它们使用彼此独立的配置树

存储布局：

```
~/.aws/opencode/
├── opencode.json          # MCP servers + per-agent tool gating (written by museloop install)
├── museloop-grants.json        # museloop's record of the tool grants and plugin mcp entries it wrote
├── package.json           # written by opencode on first launch
├── node_modules/          # ~57 MB, written by opencode on first launch
└── agents/
    ├── code_supervisor.md
    ├── developer.md
    └── ...
```

## 权限与工具映射

OpenCode 通过每个 agent 文件里的 `permission:` YAML frontmatter 原生强制执行权限。museloop 在安装时把自己的 `allowedTools` 列表翻译成 OpenCode 的 `permission:` 字典——**不需要在 `utils/tool_mapping.py` 里加任何条目**。

权限决策归 museloop 所有，因此翻译器只会产出 `allow` 或 `deny`。`ask`（OpenCode 原生的运行时提示）被有意永不写入，这让 OpenCode 与其他 museloop provider（Kiro、Q、Claude Code）保持一致——在那些 provider 中，被允许的工具是直接放行的。

### 汇总

| museloop 分类 | 启用的 OpenCode 工具 |
|---|---|
| `execute_bash` | `bash` |
| `fs_read` | `read` |
| `fs_write` | `edit`, `write` |
| `fs_list` | `glob`, `grep` |
| `fs_*` | `read`, `edit`, `write`, `glob`, `grep` |
| `@builtin` | 无——这是 provider 外壳的选择器，不是工具授权（与 `utils/tool_mapping.py` 中一样） |
| `@<mcp-server-name>` | 在 `opencode.json` 中处理（不在 frontmatter 里） |

不属于任何启用分类的工具默认 `deny`。以下工具无论 `allowedTools` 如何都有硬编码策略：

| 工具 | 策略 | 原因 |
|---|---|---|
| `task` | deny | 子 agent 会逃出 museloop 的 terminal 追踪 |
| `question` | deny | 会无限期阻塞无人值守流程 |
| `webfetch`, `websearch`, `codesearch` | deny | 网络出口——只能显式开启 |
| `todowrite`, `skill` | allow | 内存内/增量式，没有副作用 |

若要允许包括上述工具在内的全部 13 个工具，在 profile 中设置 `allowedTools: ["*"]` 并重新运行 `museloop install`。与其他 provider 不同，`museloop launch --yolo` 在 `opencode_cli` 上**不会**在运行时放宽权限——见下方 [`museloop launch --yolo` 只在安装时生效](#museloop-launch---yolo-只在安装时生效)。

### `museloop launch --auto-approve`

`museloop launch` 上的 `--auto-approve` 符合全仓库一致的语义：它只跳过 museloop 启动时的确认提示。工具限制仍然会被强制执行，而且这个标志不会修改 `OPENCODE_CONFIG_DIR` 里的任何文件。它**没有**对应的 `museloop install` 版本——安装时的权限完全由 profile 的 `allowedTools` / `role` 决定。

## Skills

museloop 的 skills（例如 `museloop-supervisor-protocols`、`museloop-worker-protocols`）通过 OpenCode 原生的 **`skill` 工具**以渐进加载的方式暴露给 OpenCode agent——它们**不会**被塞进 agent 的系统提示词里。

在 `museloop install --provider opencode_cli` 时，museloop 会创建一个符号链接：

```
~/.aws/opencode/skills → ~/.aws/museloop/skills/
```

OpenCode 会自动发现 `<OPENCODE_CONFIG_DIR>/skills/`，并通过 `skill` 工具提供其内容。元数据（名称、描述）会提前列出；skill 正文则按需加载。这意味着：

- `~/.aws/museloop/skills/` 下新增或删除 skill，会在下一次 OpenCode 启动时生效，无需重新安装。
- agent 的系统提示词保持精简——只有 `profile.system_prompt`/`profile.prompt` 会被写入 `.md` 正文，没有目录注入。
- museloop 的 `load_skill` MCP 工具仍然可用，作为获取同一内容的第二条路径（跨 provider 对等）。

## 状态检测

该 provider 从 tmux 捕获缓冲区（去掉 ANSI 序列）检测终端状态：

| 状态 | 标志 |
|---|---|
| `IDLE` | `ctrl+p commands` 底栏，没有 `esc interrupt` |
| `PROCESSING` | `esc interrupt` 底栏键位 |
| `COMPLETED` | `▣ <agent> · <model> · Ns` 完成标志，随后是空闲底栏 |
| `WAITING_USER_ANSWER` | `△ Permission required` 或 `△ Always allow` 标题 |
| `ERROR` | CLI 退出回到启动它的 shell，或者初始化显示了错误/帮助信息 |
| `UNKNOWN` | 没有可识别的状态标志 |

Mini 用 `ctrl+p menu` 表示就绪，用 `esc interrupt`（在更窄的宽度下是 `esc stop`）表示处理中，用 `<agent> · <model> · <duration>` 后跟当前空闲底栏表示完成。权限对话框保留 `△` 标题。结果取自终端回滚中的最后一个已完成轮次，不包含 `›` 用户提示符和轮次摘要。请把窗格留得足够宽，以便完整显示底栏和摘要而不被截断；手动隐藏这些标志或改动固定键位绑定都可能导致检测失败。终端输出提取受 museloop 的回滚捕获上限约束，因此很长的结果可能无法完整获取。

## MCP Server 接线

`museloop install --provider opencode_cli` 会把 MCP server 声明写入 `~/.aws/opencode/opencode.json`：

- agent profile 中的每个 `mcpServers` 条目都会被添加到顶层 `mcp` 键下
- server 的工具在全局默认被拒绝（`tools` 下的 `"<servername>*": false`）
- 在 `agent.<agent_id>.tools` 下按 agent 重新启用
- 当来源声明了 `cwd` 时，条目会带上它。Agent plugin 的 server 总是会带——它们的工作目录默认是该 agent plugin 的 `PLUGIN_ROOT`——因此命令或参数相对于自身目录的 agent plugin 会从正确的位置启动，而不是从 OpenCode 的工作区目录启动

agent ID 是 profile 解析后的 `name:`——与已安装的 `.md` 文件名以及运行时 `opencode --agent <id>` 参数使用的是同一个标识符。这样无论 profile 叫什么名字，文件名、`--agent` 参数和 `opencode.json` 的键都保持一致。（安装时直接拒绝含路径分隔符的 `name:`；`to_opencode_agent_id` 仍会把 `/` 压成 `__`，作为对其他调用方的纵深防御。）

因为 ID 来自解析后的 `name:` 而不是文件名，两个不同的 profile 文件可能解析出同一个 ID。`museloop install` 会拒绝第二次安装，而不是覆盖第一次，并同时报出两个 profile 的名字以便重命名。只有已安装的 profile 才拥有某个 ID：同样 `name:` 的内置打包 profile 或未安装的本地 profile 不会造成阻塞。归属信息是从目标路径上的已安装上下文副本读取的（配置的 `agents.dirs.museloop_installed` 目录，以及配置了覆盖时的默认目录），而不是从 profile 发现机制读取；同样的检查也保护着所有 provider 的安装，因为它们都写这份副本。`OPENCODE_AGENTS_DIR` 中的 agent 文件也会在该目录自身的规则下被探查，所以在该目录会折叠大小写的系统上，仅大小写不同就与已安装项冲突的名字同样会被拒绝，即便上下文目录不折叠大小写。由早于 `x-museloop-source-stem` 标记存在的 museloop 版本写下的上下文副本无法证明自己属于哪个 profile；错误信息会提示你删掉该副本并重新安装，而被删掉的上下文副本遗留的 agent 文件也会以同样方式被拒绝。

### 你的 `agent.<id>` 条目归你自己编辑

`opencode.json` 是一个共享文件，预期由你手工编辑，因此 museloop 会**合并进** `agent.<agent_id>`，而不是重写它。你在 museloop 安装的 agent 上设置的 `model`、`prompt`、`temperature` 或工具策略——包括 `"bash": false` 或你自有 server 的授权——都会在每次 `museloop install`、每次 agent-plugin 刷新以及卸载之后保留下来。

因此，收回某个授权只限于 museloop 能够*证明*属于自己的键：

- 记录在 `museloop-grants.json` 中的键——这是 museloop 写在 `opencode.json` 旁边的附属文件，列出它按 agent 授予的 `<servername>*` 键；以及
- 路径解析后落在 museloop 的 agent-plugin 存储内部的任何 `mcp` 条目所对应的 `<servername>*`，这让早于该附属文件的安装留下的授权也能被清理

museloop 没有记录、也无法定位到 agent-plugin 存储中的 `<servername>*` 键会被原样保留，而不是靠猜删掉。

如果 `museloop-grants.json` 读不了（不是合法 JSON、不是合法 UTF-8、不可读、是个目录，或者根本不是授权记录），museloop 会原样留着它，打一条点名的告警，并且在它变成可读的授权记录之前不往里写任何东西。请手工修复该文件而不是删除它。删除它会丢掉每个 agent 已记录的授权，因此 museloop 只保留 agent-plugin 存储这一路证据；而某个 profile server 的授权——由 museloop 写入，但在该 agent 下次安装之前 profile 就把它丢掉了——会一直留在 `opencode.json` 里，直到你手动移除。它还会丢掉下文描述的 `"mcp"` 指纹：一旦 `MUSELOOP_HOME_DIR` 迁移过，指纹就成了「某个指向旧 agent-plugin 存储的条目归 museloop 所有」的唯一证据（`is_museloop_owned_mcp_entry`，通过 `is_orphaned_recorded_mcp_entry`）。没有它，museloop 会把同名插件 server 报成冲突，既不更新也不禁用该条目。

如果 `museloop-grants.json` 写不了（只读目录、磁盘已满），museloop 会打一条告警并照常安装。写入失败会保留旧记录，告警会说明这意味着什么。对某个 agent 的授权来说，插件 server 的授权仍可通过插件存储的包含关系收回（当没有任何行列出它时），而某个 profile server 的授权——如果安装添加了它，但在该 agent 下次安装之前 profile 把该 server 丢掉了——只要附属文件可写就会保留下来；旧记录里已有的授权保留其证据。

profile 不再提及的授权，只有在记录说明了之后才会被收回：museloop 先写记录，第二步才从 `opencode.json` 里移除该键。插件 server 的授权同样如此：记录列出该键时，插件存储的包含关系不会改变这个顺序。当记录写不了时，该授权会留在 `opencode.json` 里（告警会点名它），由下一次能写记录的安装收回。所以记录里绝不会出现 museloop 已经移除过的键，而你在收回被记录之后手工添加的键也不会被当成 museloop 的。经包含关系证明、但没有任何行列出的授权，没有东西与它相抵触，因此会被立即收回。如果记录写完之后 `opencode.json` 写不了，museloop 会把旧的行放回去。如果 museloop 在两次写入之间被杀掉，该授权会以没有记录行的形式留在 `opencode.json` 里，museloop 之后也不会再移除它：请手工删掉。更老的 museloop 在一次失败的收回之后遗留的记录仍会列出该键；用当前版本进行的第一次安装会像那个更老的 museloop 那样移除一次同名键，并记录这次收回；而写不了记录的安装则改为保留该键。

对于插件 server 的 `"mcp"` 指纹，museloop 回退到包含关系这一路证据，而它在 `MUSELOOP_HOME_DIR` 迁移后无法存活：迁移之后，museloop 无法证明该条目归自己所有。

同样这两路证据决定哪些 `mcp` 条目归 museloop 所有。对于它写入的每个 agent-plugin server，museloop 都会在 `museloop-grants.json` 中记录该条目的 SHA-256 指纹（放在 `"mcp"` 下；指纹忽略 `enabled`）。`~/.aws/opencode` 不跟随 `MUSELOOP_HOME_DIR`，因此两个 museloop home 共享同一份 `opencode.json` 和附属文件。位于当前 agent-plugin 存储内部的条目归 museloop 所有。位于另一个存储内部的条目，只有当那个存储的插件目录消失后（例如 `MUSELOOP_HOME_DIR` 迁移之后）才归 museloop 所有：这时 museloop 会在安装时更新它，并在没有已安装插件投递它时设置 `"enabled": false`。只要另一个存储的插件目录还在，另一个存活的 museloop home 可能正在使用该条目，因此 museloop 会让它保持启用且不变，并把同名插件 server 报成冲突。你手工编辑过的条目不再匹配它的指纹，此时只有当它的路径解析后落在当前 agent-plugin 存储内部才归 museloop 所有。其他一切都是你的：museloop 会把同名插件 server 报出来而不是覆盖你的条目，也绝不会禁用它。

「你的工具策略会保留下来」有一个例外，而且它早于这套行为：某个授权会在每次刷新时*被重新应用*，所以在 museloop 为该 agent 授权的某个 server 上手工设置 `"<servername>*": false`，会在该 agent 下次安装或某个插件变更时被覆盖回 `true`。要把这样一个 server 保持关闭，请把它从 agent 的 profile 中移除，而不是在这里拒绝它。重新安装一个 profile 已不再声明 `mcpServers` 的 agent，会收回 museloop 为它做的授权；只有在 `agent.<agent_id>` 条目里除了那些授权别无他物时，才会把该条目整个删掉。

`MUSELOOP_TERMINAL_ID` **不会**被写入 `opencode.json`。OpenCode 会派生 MCP 子进程，这些子进程继承 tmux 窗口的环境，因此 terminal ID 自然地传递下去——与 Kiro 用的是同一套机制。这也包括某个 profile 或 agent plugin 在 server 的 `env` 中声明的值：`museloop install` 会把它丢掉并打一条告警，对两个 provider 都一样（#1062）。OpenCode 会把条目里的 `environment` 叠加在继承到的环境之上，因此一个被声明的值否则会让 server 以另一个 terminal 的身份启动，而 museloop 的 MCP 门禁正是基于它做鉴权的。其他所有 `env` 值都按声明写入。

## 端到端测试

```bash
# Install profiles first
museloop install examples/assign/data_analyst.md --provider opencode_cli
museloop install examples/assign/report_generator.md --provider opencode_cli
museloop install developer --provider opencode_cli

# Start museloop server
uv run museloop-server

# Run all OpenCode CLI e2e tests
uv run pytest -m e2e test/e2e/test_assign.py -k opencode -v

# Run a single test
uv run pytest -m e2e test/e2e/test_assign.py::TestOpenCodeCliAssign::test_assign_with_callback -v

# Real Codex supervisor -> OpenCode v2 developer -> supervisor via MCP handoff
uv run pytest -o addopts='' -m e2e test/e2e/test_opencode_v2_delegation.py -v
```

`test_assign_with_callback` 测试覆盖全部四种编排模式：
- **assign**（非阻塞）：创建主管 terminal 并保持 IDLE
- **send_message**（收件箱投递）：worker 把结果推送到主管收件箱
- **状态流转**：在并发 terminal 上经历 IDLE → PROCESSING → COMPLETED
- **handoff**（阻塞）：收件箱投递触发主管状态流转

## 已知限制

### `museloop launch --yolo` 只在安装时生效

与其他所有 museloop provider 不同，`opencode_cli` 在运行时**不**理会 `museloop launch --yolo`。权限在 `museloop install` 时被固化进已安装 agent 的 frontmatter `permission:` 块，无法通过启动标志放宽。

原因，按 OpenCode 世代划分（对照 OpenCode 1.19.6、2.3.2 以及 2026 年 11 月的 OpenCode 源码核查过）：

OpenCode 有一个自动批准标志 `--auto`，`--yolo` 和 `--dangerously-skip-permissions` 是它的隐藏写法。它只批准那些本来会询问的请求，绝不覆盖显式的拒绝。`museloop install` 把 13 个工具分别写成 `allow` 或 `deny`，从不写 `ask`，因此在任何一个世代上，该标志都无法放宽一个受限的 profile。

- **OpenCode v2。** museloop 启动 `opencode mini`，而 `mini` 会拒绝该标志（`Unrecognized flag: --auto`）。完整 TUI 和 `opencode run` 接受它，但 museloop 不启动这两者。museloop 没有可以传的标志。
- **OpenCode v1。** museloop 启动完整 TUI，它接受 `--auto`，但 museloop 在 `--yolo` 时不会传它。如果传了，该标志会批准下文提到的两个 v1 提示。它仍然不会改变那 13 个工具的规则。

**要在 `opencode_cli` 上获得不受限制的访问：**

```bash
# 1. Edit the profile's frontmatter so it contains:
#    allowedTools: ["*"]

# 2. Re-run museloop install — this rewrites the permission: block with all tools set to allow.
museloop install my_agent --provider opencode_cli

# 3. Launch normally (omit --yolo — it would emit a warning and still only honour what's installed).
museloop launch --agents my_agent --provider opencode_cli
```

`allowedTools: ["*"]` 能做什么、不能做什么：

- 它把 13 个工具全部设为 `allow`，包括那五个原本一律被拒绝的工具（`task`、`question`、`webfetch`、`websearch`、`codesearch`）。
- 放宽后的权限存放在已安装的 agent 里，因此会作用于之后的每一次启动，直到 profile 被修改并重新安装。在其他 provider 上 `--yolo` 只作用于一次启动。
- **OpenCode v1 仍可能弹出提示。** 它的默认行为会在触碰项目之外的路径（`external_directory`）以及检测到重复工具调用（`doom_loop`）时询问。museloop 不写这两项，因此一个无人值守的 v1 worker 即使带着 `["*"]` 也可能卡在这两个提示上。它们正是 `--auto` 在 v1 上会批准的提示。OpenCode v2 默认允许 `external_directory`，也没有 `doom_loop` 检查。

一个在启动时就能生效的 `--yolo`，必须为那一次启动替换掉已安装 agent 的权限块。museloop 今天不这么做。

### 项目本地的 `opencode.json` 覆盖

OpenCode 的配置合并优先级把当前工作目录下的项目本地 `opencode.json` 排在 `OPENCODE_CONFIG`（museloop 管理的文件）**之上**。如果你在某个自带 `opencode.json` 的目录里执行 `museloop launch`，而其中的 `agent.<name>.tools` 或 `tools` 条目与 museloop 的冲突，那么该 agent 的 MCP 接线可能被静默覆盖。

**变通办法：** 在启动 museloop 前删掉或重命名项目本地的 `opencode.json`，或者把它移到 `.opencode/` 下（OpenCode 也会搜索该子目录，但优先级更低）。

### 滚动会进入 tmux 复制模式

当你在 museloop 管理的 OpenCode terminal 里滚动（鼠标滚轮或触控板）时，tmux 会进入复制模式，而不是滚动 TUI 的会话历史。这是有意为之。

museloop 启动 OpenCode 时会设置 `OPENCODE_DISABLE_MOUSE=1`，从而阻止 OpenCode 请求应用级鼠标上报模式（`\x1b[?1000h`）。没有这个请求，tmux 就不会把滚动事件转发给 OpenCode 进程——它会拦截它们并进入复制模式。

这样取舍的原因：如果滚动事件归 OpenCode 所有，滚动会话历史就会把完成标志（`▣ <agent> · <model> · Ns`）推出屏幕。底栏（`ctrl+p commands`、`esc interrupt`）固定在 TUI 底部，无论滚动位置如何都保持可见，因此 IDLE 和 PROCESSING 的检测不受影响。但 COMPLETED 的检测要求捕获到的画面里同时存在完成标志和空闲底栏——如果标志已经滚出屏幕，即使 agent 已经结束，museloop 也永远不会检测到 COMPLETED。禁用鼠标可以保证画面锁定在最近一次渲染上。

按 `q` 或 `Escape` 退出复制模式。如果需要阅读更早的会话历史，请用 `get_output` API 端点或 `/terminals/<id>/output` 端点获取完整的捕获日志。

### `opencode.json` 的并发写入

并行的 `museloop install --provider opencode_cli` 调用（例如来自批处理脚本）可能在共享的 `~/.aws/opencode/opencode.json` 文件上发生竞态。后写入的一方可能覆盖掉前者的 agent 条目。**顺序安装是安全的。** 文件锁留待将来的版本处理。

`museloop-grants.json` 是原子写入的（临时文件 + 重命名），因此不会观察到半写状态——但它和 `opencode.json` 一样是整文件写入，所以在并行安装下以同样的方式发生竞态。

## 排障

### 首次启动 TUI 空白（5–30 秒）

首次启动时 OpenCode 会把 `@opencode-ai/plugin` 安装到 `~/.aws/opencode/node_modules/`。在 `npm install` 完成之前终端会显示为空白。museloop 的 120 秒初始化超时已自动覆盖这段时间。

若要在第一次 museloop 启动前预先填充 `node_modules/`（可选）：
```bash
OPENCODE_CONFIG_DIR=~/.aws/opencode opencode --help
```

### 服务端报 "Unknown provider" 错误

确认运行在 9889 端口上的 museloop 服务端是**开发版本**，而不是预装的二进制：
```bash
# Stop the existing server on port 9889 first (Ctrl-C in its terminal,
# or stop its service), then start this checkout's editable source.
uv sync --group dev
uv run python -c 'import museloop; print(museloop.__file__)'
uv run museloop-server --port 9889
```

### 鉴权 / 模型错误

模型鉴权由 OpenCode 自身处理。请确认你想用的模型 provider 的凭证已配置好。检查 `~/.config/opencode/opencode.json`（你的个人配置）里的 provider API key，或者在启动前通过环境变量设置。

### 权限提示阻塞了自动化流程

museloop 在权限 frontmatter 里只产出 `allow` 或 `deny`，所以对 museloop 管理的工具不应出现 `△ Permission required`。如果出现了：
1. 确认 profile 的 `allowedTools` / `role` 授予了相关工具并重新安装——museloop 会把允许的工具直接翻译为 `permission: allow`。
2. 如果提示来自 museloop 词表之外的工具，请在 tmux 窗口里手工应答。OpenCode 的 museloop 集成不支持运行时的权限绕过。

### `Unrecognized flag: --agent` 或 Mini 初始化失败

museloop 使用服务端的 `PATH` 探测 CLI，然后用 worker shell 的 `PATH` 启动它。以下检查请在两个环境中都跑一遍：启动 `museloop-server` 的环境（如果有服务环境，也包括它）以及 worker 的 tmux shell 内部：

```bash
printf '%s\n' "$PATH"
command -v opencode
opencode --version
opencode --help
# For v2:
opencode mini --help
```

两个环境必须解析到同一个 OpenCode 可执行文件和同一个版本。如果不一致，就把它们的 `PATH` 值对齐，然后重启服务端并重建 worker。
服务端找到的是 v1 而 worker 跑的是 v2，就会出现 `Unrecognized flag: --agent`。
请按上面的方式确保 museloop 服务端运行的是这份修改后的检出代码。
V2 必须以 `mini --standalone` 启动；只是在复用共享服务的情况下加上 `mini`，可能把 MCP server 挂到错误的 terminal 上。
如果初始化报告了退出，检查错误信息里的窗格尾部，看是否缺少凭证、模型无效、缺少已安装的 agent 或配置错误。
不要靠传 `--auto` 来绕过权限失败。

### 状态卡在 `PROCESSING`

可能的原因：
- OpenCode 启动了但 TUI 还没绘制出来（暂时性的——轮询器会自行恢复）
- `node_modules` 的安装还在进行中（最多等 120 秒）
- `opencode` 二进制不在 tmux 窗口 shell 的 PATH 上（在 tmux 里执行 `echo $PATH` 检查）
