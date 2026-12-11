# 技能（Skills）

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概述

技能（skill）是一段可复用的说明性内容——领域知识、约定、流程、规范——可以在多个 agent 配置之间共享。你不必在每个需要这些说明的 agent 配置里重复同一套指令，而是把知识定义为一个技能一次，再从任意配置引用它。

技能是惰性加载的：启动时只把技能名与描述注入 agent 的提示词。完整内容在 agent 判断自己需要时再按需取回，从而保住上下文窗口预算。

全局技能库位于 `~/.aws/museloop/skills/`。内置技能与用户创建的技能之间没有区别——你可以编辑、替换或删除任意技能，包括那些默认技能。除全局技能库之外，museloop 还能从你注册的额外目录中发现技能（例如某个项目自带的技能目录）——见下文的[附加技能目录](#附加技能目录)。

## 何时使用技能

在以下情形使用技能：

- **多个 agent 需要同一份知识。** 跨 agent 配置通用的测试约定、编码标准、部署流程或通信协议。
- **你想让 agent 配置保持聚焦。** 配置应当定义 agent *是谁*（角色、工具、MCP server）；技能定义 agent *会做什么*。
- **你想节省上下文窗口预算。** 一个只做简单文件重命名的 agent，不需要在启动时就载入一份两千字的数据库迁移指南。有了技能，agent 只在相关时才加载完整内容。
- **你需要组织内部的知识。** 为团队内部工具、评审流程或领域特定工作流准备的定制技能。

## 技能文件结构

技能是一个包含 `SKILL.md` 文件的目录。目录名必须与 YAML frontmatter 中的 `name` 字段一致。

```
python-testing/
└── SKILL.md
```

技能还可以带一个 `references/` 目录，放置 `SKILL.md` 链接到的 Markdown 页面，供 agent 在需要时阅读细节。`museloop-provider`、`museloop-event-plugin` 与 `museloop-contributing` 就是这样做的内置技能。`museloop skills add` 会复制整个目录，因此这些页面会随技能一起安装。

`SKILL.md` 有两个必填的 frontmatter 字段——`name` 与 `description`——之后是 Markdown 形式的技能正文：

```markdown
---
name: python-testing
description: Python testing conventions using pytest, fixtures, and coverage requirements
---

# Python Testing Conventions

Use pytest for all test files. Place tests in a `test/` directory mirroring
the `src/` structure...
```

`description` 是 agent 在启动时看到、并据此判断是否加载该技能的内容。把它写得足够有信息量，让 agent 能做出这个判断。

## CLI 命令

### `museloop skills list`

列出所有已安装技能及其名称与描述。

```
$ museloop skills list
Name                        Description
museloop-supervisor-protocols    Supervisor-side orchestration patterns for assign, handoff, and idle inbox delivery in museloop
museloop-worker-protocols        Worker-side callback and completion rules for assigned and handed-off tasks in museloop
```

### `museloop skills add <folder-path> [--force]`

从本地目录把一个技能安装进技能库。

```bash
# Install a new skill
museloop skills add ./python-testing

# Overwrite an existing skill
museloop skills add ./python-testing --force
```

校验按顺序检查：
1. 路径是目录
2. 目录里有 `SKILL.md` 文件
3. frontmatter 中 `name` 与 `description` 均非空
4. 目录名与 frontmatter 的 `name` 一致
5. 名称中没有路径穿越字符（`/`、`\`、`..`）
6. 技能尚不存在（除非传了 `--force`）

安装完成后，所有 provider 都会自动感知新技能——Copilot CLI 的 agent 文件会立即刷新，其他 provider 则在下一次创建终端时感知变更。

### `museloop skills remove <name>`

从技能库中删除一个已安装技能。

```bash
museloop skills remove python-testing
```

删除后，所有 provider 都会自动感知变更——Copilot CLI 的 agent 文件会立即刷新，其他 provider 则在下一次创建终端时感知变更。

### 内置技能播种

内置技能在 `museloop-server` 启动时自动播种——不需要手动操作。如果同名技能已经存在，就会跳过它——你做过的修改得以保留。museloop 升级后，重启服务器会把任何新增的内置技能播种进来，且不会覆盖你的改动。你也可以运行 `museloop init` 手动播种。

**内置技能改名。** 事件插件编写技能 `museloop-plugin` 现已更名为 `museloop-event-plugin`。升级时，若无人编辑过旧目录，`museloop init`（以及 `museloop-server` 启动）会删除旧的 `museloop-plugin` 目录：当它与当前技能一致时，或与某个发布版本附带的副本一致时（frontmatter 的 `name:` 行除外）。从 v2.3.0 到 v2.5.5 之间的每次安装都播种过这样一个副本，因此升级后旧目录会消失。若目录两者都不匹配，可能含有本地改动，于是会保留并给出警告，此后两个目录都会出现在目录列表里，直到你删掉旧的（`museloop skills remove museloop-plugin`）。以精确名称列出该技能的 agent 配置（`skills: ["museloop-plugin"]`）必须改为 `museloop-event-plugin`；像 `museloop-*` 这样的通配仍然匹配。

**刷新一个你没编辑过的内置技能。** 播种永不覆盖已安装的技能，因此已安装的副本会保留首次播种它的那一版文本。在上面那次改名之后，这段文本仍可能把 agent 指向 `museloop-plugin`。这会影响从 v2.3.0 到 v2.5.5 之间播种过的安装中的 `museloop-contributing`，以及从 v2.5.5 播种过的安装中的 `museloop-agent-plugin-creator` 与 `museloop-agent-plugin-audit`。要拿到某个你没编辑过的技能的当前文本，删掉它再重新播种：

```bash
museloop skills remove museloop-contributing
museloop init
```

`museloop init` 只播种缺失的技能，因此它会用当前文本把删掉的那个恢复回来，其余技能原样不动。不要对你编辑过的技能这么做：删除它会连同你的编辑一起删掉。

museloop 自带的内置技能包括：

| 技能 | 说明 |
|---|---|
| `museloop-agent-routing` | 在委派之前，为专业性工作找出最佳已安装配置 |
| `museloop-supervisor-protocols` | 面向主管的多 agent 编排模式：`assign`、`handoff`、基于空闲的消息投递 |
| `museloop-worker-protocols` | 面向 worker 的回调与完成规则，覆盖被分配与被交接的任务 |
| `museloop-agent-plugin-creator` | 从空目录编写一个新的 Agent Plugins 1.0.0 包：`plugin.json` 清单、`skills/`，以及可选的 `mcp.json` |
| `museloop-agent-plugin-audit` | 依据内置 schema 与 Agent Skills 限制审计既有的 Agent Plugins 1.0.0 包——这些限制 `museloop plugin validate` 只会告警；审计使用随包附带的校验器，无需安装 museloop |

## 附加技能目录

除全局技能库之外，museloop 还能从通过 `extra_skill_dirs` 设置注册的额外目录中发现技能。这与 agent 配置的 `extra_agent_dirs` 机制一致。

与 `museloop skills add` 会把技能目录**复制**进全局技能库不同，额外目录是**原地扫描**的——什么都不会被复制。这让你可以把项目的技能留在项目仓库里（例如 `<repo>/.museloop/skills`）并注册该目录，于是技能始终以其源位置为准：编辑会在下一次创建终端时被感知，不存在第二份需要同步的副本，技能也随项目一起纳入版本控制，而不必在每次改动后重新添加。

每个注册的目录只扫描一层——每个含 `SKILL.md` 的直接子目录都被视为一个技能，没有 `SKILL.md` 的子目录被忽略。因此注册的路径可以是一个宽泛的项目根目录；只有其中的技能子目录会被取用。

**解析顺序。** 先搜索全局技能库，然后按配置的顺序搜索 `extra_skill_dirs`。某个名称的第一个*有效*匹配者胜出，因此全局技能库中的技能不会被后面某个额外目录中的同名技能遮蔽，而一个无效（无法加载）的目录也不会遮蔽后面同名的有效目录——`museloop skills list` 与 `load_skill` 会把一个名称解析到同一个技能。

**配置。** 附加技能目录存放在 `~/.aws/museloop/settings.json` 的 `skills.extra_dirs` 下，通过 `/settings/skill-dirs` API 管理。请求/响应格式见 [configuration.md](./configuration.md#技能skills)。

## Agent 插件提供的技能

除全局技能库与额外目录外，技能的第三个来源是已安装的 **agent 插件**——一个符合公开 [Agent Plugins 1.0.0](https://agent-plugins.org/specification) 规范的可移植包。安装与管理见 [agent-plugins.md](./agent-plugins.md)。（不要与 museloop 的[事件插件](./plugins.md)混淆，后者响应服务端事件，不提供任何技能。）

```bash
museloop plugin add https://github.com/owner/repo
```

**Agent 插件的技能是投影进全局技能库的**，而不是从第四个位置扫描的。已安装 agent 插件中的每个有效技能，都会在 `SKILLS_DIR` 内物化成一个受管的符号链接：

```text
~/.aws/museloop/skills/<skill-name>
    -> ~/.aws/museloop/agent-plugins/<plugin>/skills/<skill-name>
```

这是刻意为之，而非巧合。若把 agent 插件的根目录注册为额外目录，那么它能覆盖基于目录列表的 provider，却会**完全漏掉 Kiro CLI 与 OpenCode**：Kiro 只收到以 `SKILLS_DIR` 为根的 [`skill://` 通配](#kiro-cli)，OpenCode 则通过一个指向 `SKILLS_DIR` 的符号链接读取——因此存放在别处的技能对两者都不可见，包括 museloop 自己的默认 provider。投影进技能库意味着[按 Provider 区分技能的工作方式](#各-provider-的技能工作方式)中描述的每种机制都能自动拾取 agent 插件技能，无需为每个 provider 单独改动，启动路径也不必新增文件系统扫描。

**链接以不带前缀的技能名命名。** 技能目录名必须等于其 frontmatter 的 `name`，因此不重写 agent 插件的字节就不可能加命名空间前缀——而 museloop 从不重写这些字节。用 `museloop plugin list` 查看某个技能由哪个 agent 插件提供。

**冲突按固定规则解决，绝不静默处理：**

1. **内置技能或用户添加的技能永远优先。** 如果某个名称已被播种的技能、`museloop skills add` 安装的技能，或某个 `extra_skill_dirs` 技能占用，那么该 agent 插件的技能不会被投影，并有一条 `SKIPPED` 结果指明这次冲突。原本的技能照旧解析。
2. **在两个 agent 插件之间，字典序最小的清单名胜出**，其余每个都会收到一条指明胜出者的结果。该规则只读取持久化的清单名——绝不依据安装顺序、时间戳或目录扫描顺序——因此结果取决于*安装了哪些* agent 插件，而不是*它们如何*被安装。于是安装一个字典序更靠前的 agent 插件可能重新分配一个已有的投影；此时 museloop 会额外发出一条警告，指明原先的提供方与新的提供方。

**投影是派生状态。** 每次安装、更新与删除都会从头重建投影，并在 `museloop plugin list` 时清扫悬空链接。目标已消失的投影链接不会被枚举出来——这与跳过任何无效技能目录所用的 `is_dir()` / `SKILL.md is_file()` 判据完全相同——因此它永远不会让终端启动失败。

在无法创建符号链接的系统上（未开启开发者模式或未提权的 Windows），museloop 会退回到复制技能内容并报告这次退化。在 `settings.json` 中设置 `"skills": {"projection_mode": "copy"}` 可以显式指定这一点。

**一份复制出来的投影，在 museloop 再次触碰它之前就证明自己属于 museloop。** 指向 agent 插件技能库的符号链接显然就是 museloop 的；复制出来的目录则不是，因此每一份都带有一个 `.museloop-projection.json`，记录 museloop 所写字节的摘要。museloop 只在该摘要仍然校验通过时才替换或删除一个复制出来的目录——由此产生三条值得知晓的后果：

- **你原地编辑过的副本属于你。** 它会被原样留下，不会被覆盖或删除，并且始终会被报告。移除该 agent 插件后，你编辑过的目录会保留下来；若不想要，请手动删除。你看到的具体结果取决于目录里的内容：仍含 `SKILL.md` 的目录会被识别为你自己的技能，并报告为 `projection.preexisting_collision`，*同时*附带一条 `projection.sweep_skipped_unmanaged` 记录，说明 museloop 放弃了对该名称的主张而未删除任何东西。没有 `SKILL.md` 的目录、普通文件，或指向 agent 插件技能库之外的符号链接，都会被报告为 `projection.target_not_ours`。
- **位于投影技能名称处的普通文件永不被删除。** museloop 只会在那里放符号链接与目录，因此文件按定义就不是它自己的。
- **在 museloop 开始记录摘要之前写下的副本**，若仍与 agent 插件自身的技能逐字节相同，会在下一次重建时被接管并重新标记；若不相同，则视为你的。请注意这是双刃的：一份*你*手工复制出来、恰好与 agent 插件技能逐字节相同的副本，与 museloop 自己的副本无法区分，也会被当作受管投影接管。

该标记与持有它的目录绑定——它记录的是技能名，而标记一个不同名称说明不了任何问题——因此把一个投影出来的技能复制到另一个名字下并不会带走所有权。它是一个点文件，因此对技能发现不可见，也永远不会成为技能的一部分。`museloop skills add` 会把它剥掉，因此从复制出的投影构建出来的技能毫无疑问属于你。

## Agent 如何发现技能

默认情况下，每个已安装的技能对每个 museloop agent 都可用。agent 启动时，museloop 会往提示词里追加一段目录清单，列出每个可用技能的名称与描述，并指示使用 `load_skill` MCP 工具取回完整内容。随后 agent 根据手头的任务自行决定何时、是否加载各个技能。

### 按 agent 限定目录范围（`skills`）

若只想向某个 agent 宣传一部分技能，在它的配置 frontmatter 中设置 `skills` 字段——一个技能名模式的列表，每个模式要么是精确名称，要么是区分大小写的 [`fnmatch`](https://docs.python.org/3/library/fnmatch.html) 通配。只有匹配上的技能会出现在该 agent 的目录清单里，其余的干脆不会向它宣传。一个匹配不到任何已安装技能的模式会被记为警告，以便发现拼写错误与过期名称。

这只限定注入的**目录清单**——它控制的是 agent *看到*哪些技能被宣传，而不是它能*加载*哪些技能。技能解析不变：`load_skill` 仍能按名称解析任何已安装技能，因此这是一个提示词相关性/降噪控制，而不是访问边界。（如果你需要严格的按 agent 允许名单，那必须在 `load_skill` 路径中强制执行——此处不在范围内。）

这只适用于会收到注入目录清单的运行时提示词 provider（Claude Code、Codex、Antigravity CLI、Kimi CLI、MiniMax Code）。原生投递技能的 provider（Kiro CLI、OpenCode、GitHub Copilot CLI）会忽略该字段。

```yaml
---
name: ads-backend-developer
role: developer
skills: ["ads-db", "ads-query-logs"]   # exact names
---
```

```yaml
---
name: ads-cto
role: developer
skills: ["ads-*", "museloop-*"]              # globs: this project's skills + museloop built-ins
---
```

语义：

- **省略该字段** → 完整目录清单（向后兼容的默认值）。
- **模式列表** → 只有至少匹配一个模式的技能。
- **空列表 `[]`** → 不为该 agent 注入任何技能目录清单。

这让每个 agent 的目录清单保持聚焦——例如当两个项目都在同一个共享的 `extra_skill_dirs` 下注册了各自的 `skills/` 目录时，一个项目的 agent 不会看到另一个项目的技能。

你也可以在 agent 配置正文中显式指示它主动加载特定技能：

```markdown
Before starting any task, load the python-testing and code-style skills.
```

## 各 Provider 的技能工作方式

技能投递给 agent 的方式随 provider 而异。下表汇总了各自的机制：

| Provider | 注入方式 | 目录清单何时更新 | 技能取回 |
|----------|-----------------|---------------------|-----------------|
| Claude Code | 运行时提示词 | 每次创建终端 | `load_skill` MCP 工具 |
| Codex | 运行时提示词 | 每次创建终端 | `load_skill` MCP 工具 |
| Antigravity CLI | 运行时提示词 | 每次创建终端 | `load_skill` MCP 工具 |
| Kimi CLI | 运行时提示词 | 每次创建终端 | `load_skill` MCP 工具 |
| MiniMax Code | 运行时引导提示词 | 每次创建终端 | `load_skill` MCP 工具 |
| Kiro CLI | 原生 `skill://` 资源 | 每次创建终端 | Kiro 渐进式加载 |
| Copilot CLI | 安装时烘焙进 `.agent.md` | `museloop skills add/remove` 时 | `load_skill` MCP 工具 |
| OpenCode CLI | 通过 `OPENCODE_CONFIG_DIR/skills` 符号链接使用原生 `skill` 工具 | 每次创建终端 | OpenCode 渐进式加载（也可经 `load_skill` MCP 工具） |
| Cursor CLI | 运行时提示词（当前已停用——见 [Cursor CLI provider 文档](cursor-cli.md#与智能体-profile-的集成)） | v2026 中不注入 | `load_skill` MCP 工具 |
| Hermes | 不注入——在选定的 Hermes 配置中设置技能 | 不适用 | 不适用 |

### 运行时提示词 Provider（Claude Code、Codex、Antigravity CLI、Kimi CLI、MiniMax Code）

对这些 provider，技能目录清单在每次创建终端时重新构建。目录清单——一个技能名称与描述的列表——通过 provider 原生的 CLI 开关追加到系统提示词后面。

agent 在运行时调用 `load_skill` MCP 工具取回完整技能内容，该工具从 museloop server 拉取技能正文。

`museloop skills add` 或 `museloop skills remove` 之后无需任何操作——下一次创建的终端会自动反映当前已安装技能集合。

### Kiro CLI

Kiro 原生支持带渐进式加载的 `skill://` 资源。创建终端时，museloop 在 agent 的 `resources` 字段中放入两个 `skill://` 通配模式，都指向技能库目录：

```
skill://~/.aws/museloop/skills/**/SKILL.md
skill://~/.aws/museloop/skills/*/SKILL.md
```

第二个模式并非多余。Kiro 自己展开这些通配，而 `**` 对目录符号链接并无公认的唯一含义——Python 的 `glob.glob(recursive=True)` 会进入它们，`pathlib.Path.glob` 不会。[Agent 插件](agent-plugins.md)的技能是以符号链接投影进技能库的，因此在更严格的解读下，只有 Kiro 会看不见它们。单层的 `*/SKILL.md` 没有可退出的递归下钻，因此两种解读都能匹配到它们，且它恰好覆盖 museloop 所保证的一层深布局。保留 `**/SKILL.md` 是因为 Kiro 原生支持嵌套技能目录，尽管 museloop 自己的目录清单不支持。

Kiro 启动时只加载技能元数据（名称与描述），随后通过自己的渐进式加载机制按需取回完整内容——无需 MCP 工具调用。

由于 Kiro 直接从技能库读取，`museloop skills add` 或 `museloop skills remove` 带来的变更会在下一次创建终端时生效。无需刷新 agent 文件。

### Copilot CLI

技能目录清单在安装时烘焙进 agent 的 `.agent.md` 文件（`~/.copilot/agents/{name}.agent.md`）。该文件的 Markdown 正文包含 agent 的提示词，并追加了技能目录清单。YAML frontmatter（`name`、`description`）在刷新过程中保持不变。

当你运行 `museloop skills add` 或 `museloop skills remove` 时，所有由 museloop 管理的 Copilot agent 文件都会自动刷新——它们的正文内容会用更新后的技能目录清单重写，同时保留 frontmatter。

museloop 通过检查 `~/.aws/museloop/agent-context/` 中是否存在匹配的 agent 上下文文件来识别它所管理的 Copilot agent。

## 创建自定义技能

1. 创建一个以你的技能命名的目录：

```bash
mkdir my-coding-standards
```

2. 在其中创建一个 `SKILL.md` 文件：

```markdown
---
name: my-coding-standards
description: Team coding standards for Python services including naming, error handling, and logging
---

# Coding Standards

## Naming Conventions

- Use snake_case for functions and variables
- Use PascalCase for classes
...
```

3. 安装该技能：

```bash
museloop skills add ./my-coding-standards
```

安装后，该技能自动对所有 museloop agent 可用。Copilot CLI 的 agent 文件会被 `museloop skills add` 命令立即刷新；其余所有 provider 则在下一次创建终端时感知变更。

## 更新技能

你可以直接在技能库中编辑技能：

```bash
vim ~/.aws/museloop/skills/my-coding-standards/SKILL.md
```

或者用本地目录中的新版覆盖它：

```bash
museloop skills add ./my-coding-standards --force
```

运行 `museloop skills add --force` 会立即刷新 Copilot CLI 的 agent 文件；其余所有 provider 则在下一次创建终端时感知变更。如果你是在技能库中直接编辑技能文件而没有用 `museloop skills add --force`，Copilot 文件不会被刷新——请运行 `museloop skills remove <name>` 再运行 `museloop skills add <folder>` 来触发刷新，或者用 `museloop install` 重新安装受影响的 agent。

## 已知限制

- **不支持嵌套技能目录。** 技能必须是技能库的直接子目录。嵌套路径（例如 `skills/team/python-testing/`）不会被 museloop 的技能目录清单发现。Kiro 的 `skill://` 通配原生支持嵌套路径，但其他 provider 不支持。
- **额外目录中的技能到不了 Kiro CLI 或 OpenCode CLI。** 这两个 provider 直接遍历技能库路径来发现技能——Kiro 靠烘焙进 agent JSON 的 `skill://` 资源通配，OpenCode 靠指向技能库的 `OPENCODE_CONFIG_DIR/skills` 符号链接。两者都以技能库为根，因此通过[附加技能目录](#附加技能目录)注册的技能（位于技能库之外）对它们不可见。基于目录清单的 provider（Claude Code、Codex、Antigravity CLI、Kimi CLI、Copilot CLI）不受影响，因为它们收到的是由 museloop 自己扫描构建的清单，而该扫描既搜技能库，也搜每一个已注册的额外目录。要让技能对每个 provider 都可达，请把它安装进全局技能库（`museloop skills add <folder>`），而不是注册它的父目录。上面的 provider 表格描述的是注入机制，不是额外目录的覆盖范围。
- **目录清单限定只作用于宣传。** 按 agent 的 [`skills`](#按-agent-限定目录范围skills) 字段过滤的是哪些技能出现在 agent 注入的目录清单里，但不限制解析——`load_skill` 仍能按名称解析任何已安装技能。它是提示词相关性控制，不是访问边界；严格的按 agent 允许名单需要在 `load_skill` 路径中强制执行。
