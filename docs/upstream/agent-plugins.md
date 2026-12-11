# Agent 插件

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

> **与 [Event 插件](plugins.md) 不是一回事。** museloop 有两个互不相关的
> 插件系统。**Agent 插件**是符合开放
> [Agent Plugins 1.0.0](https://agent-plugins.org/specification) 规范的技能与 MCP
> server 可移植打包，可在众多 agent 客户端之间通用。**Event 插件**是运行在
> `museloop-server` 内部、对 museloop 生命周期事件作出反应的 Python 包。格式不同、
> 受众不同、代码不同。本页讲的是第一种。

> **已提交的 pin 会滞后一个发布版本，而这是结构性的。** operator 包的 `mcp.json`
> 固定一个确切已发布的版本（§7.2.1 只允许单个 `command` token，因此清单无法执行
> 任何非已发布的产物），这意味着它只能指向一个已经存在的发布版本——永远不是正在
> 构建的那个。`scripts/build_agent_plugin.py` 会拒绝这样一种 pin：其
> `museloop-ops-mcp-server` 没有为其 HTTP 请求设界；而发布流程中的
> `regenerate-agent-plugin` 作业会在发布*之后*重建各包，好让 pin 前进到包含该修复
> 的那个版本。在这样的版本出现之前，已提交的包会固定最新已发布的版本；纯重建仍然
> 有效，因为只有在构建会改变 pin、或传入 `--require-bounded-client` 时，才会去问
> 有界性这个问题。这个问题如何回答，以及该滞后对 `make check-agent-plugin` 意味着
> 什么，见 [museloop 自己的包](#museloop-自己的包)。

> [!WARNING]
> **安装一个 agent 插件，就是在运行来自该来源的不受信任代码与内容。** 插件的技能
> 会变成注入到你 agent 系统提示中的指令，其 MCP server 会成为你机器上的子进程。
> museloop 对 agent 插件**不实现任何信任模型、不做签名、不做来源验证**——规范把
> 这三者都推迟到未来的修订版，museloop 继承这种推迟，而不是自行发明一套。只从你
> 愿意在其上授予一个 shell 的来源安装插件。

## 什么是 agent 插件

一个在其根目录带有 `plugin.json` 清单的目录：

```text
my-plugin/
├── plugin.json          # required manifest
├── skills/              # optional; each immediate child is one Agent Skill
│   └── my-skill/
│       └── SKILL.md
└── mcp.json             # optional; MCP servers (see "MCP servers" below)
```

由于该格式是一个开放规范而非 museloop 的发明，同一个目录可以被任何实现了 Agent
Plugins 1.0.0 的客户端安装——museloop 自身也以该格式发布（见
[museloop 自己的包](#museloop-自己的包)）。museloop 自己端到端实际演练过的
客户端是 **Kiro CLI** 和 **Claude Code**；其他客户端的支持是该客户端自己的主张，
不是 museloop 去验证的东西。

## 前置条件

把第三方 agent 插件装进 museloop 不需要 museloop 之外的任何东西。下面两条前置
条件针对的是 **`museloop` operator 包**——也就是一个*外部*客户端为驱动 museloop 而
安装的那个包——它们也写在该包清单的 `description` 里：

| 前置条件 | 原因 |
|---|---|
| **`PATH` 上有 `uv`** | 打包的 MCP server 通过 `uvx` 启动。规范只允许单个 `command` token，因此包无法捆绑一个启动器。 |
| **`http://127.0.0.1:9889` 上有一个 museloop API server**（`museloop-server`） | 每个 operator 工具都是对该 server 的一次 HTTP 调用。 |
| **`MUSELOOP_AUTH_LOCAL_TOKEN`，仅当 museloop API 启用了认证时** | 每个工具都是一次受 scope 门控的 HTTP 调用。server 会把该 token 作为 `Authorization: Bearer …` 附带，取自启动它的那个客户端的运行环境——包本身不存储任何凭证。在 IdP 模式下，客户端还必须导出与 API 相同的 `AUTH0_DOMAIN` / `MUSELOOP_AUTH_JWKS_URI`，好让 server 能判断认证层已开启；在 local-token 模式下，光有 token 就够了，因为同一个变量既启用认证、本身又是凭证。认证关闭时，什么也不发送，也不需要任何变量。 |

**姿态是仅限 localhost。** `SERVER_HOST` 默认为 `127.0.0.1`，包永不访问远程端点，
其中没有任何东西会打开监听套接字。如果你把 `MUSELOOP_API_HOST` 或
`MUSELOOP_API_PORT` 覆盖成非 loopback 地址，你就是明知故犯地离开了这个姿态——
museloop 并不会悄悄替你改变它。

museloop **不会**替你启动 server。如果 `museloop-server` 没有在运行，一次
operator 工具调用会返回一个结构化错误，指明失败的操作及其原因。在固定本地端口上
自启动一个长驻守护进程，会把"museloop 何时在监听"的决定权从你手里拿走，因此它被
拒绝，而不是仅仅未实现。

## 管理插件

> [!NOTE]
> 下面这个命令动词是**已决定**的。决策 **M1** 记为选项 A（由 issue 作者于
> 2026-09-18 在 [the #573 design](issues/573-agent-plugins/design.md) 中签署）：
> `museloop plugin` 命名的是 agent 插件。这就撤回了一个路线图条目，因为
> `docs/plugins.md` 曾承诺为 *event* 插件提供
> `museloop plugin list / info / enable / disable`；event 插件会改用
> `museloop event-plugin …`（若该界面被构建的话）。决定动词并不等于发布它。该界面
> 仍处于门控之下；见本节下方"已构建但未发布"的说明。

```bash
# Install from a local directory
museloop plugin add ./path/to/my-plugin

# Install from a GitHub repository, optionally at a ref and/or subdirectory
museloop plugin add https://github.com/owner/repo
museloop plugin add https://github.com/owner/repo --ref v1.2.0 --subdir packages/my-plugin

# Check a candidate without installing it
museloop plugin validate ./path/to/my-plugin
museloop plugin validate ./path/to/my-plugin --json

# See what is installed, and which skill came from where
museloop plugin list
museloop plugin list --json

# Remove one (its persistent data is kept unless you ask otherwise)
museloop plugin remove my-plugin
museloop plugin remove my-plugin --purge-data
```

`list` 和 `validate` 上的 `--json` 会输出一份机器可读报告，供 CI 与脚本使用。
`museloop plugin add` 和 `museloop plugin validate` 在插件不可加载时以非零状态退出。

### 可接受的 git 来源写法

来源类型的推断是语法层面的；它不去探测文件系统。以 `./`、`../`、`/` 或 `~` 开头
的路径视为本地路径，即便其名字以 `.git` 结尾、或含有 `@` 和 `:`。对于像
`user@host:plugin` 这种有歧义的本地名字，要在前面加上 `./`；没有这个前缀，它就是
一个 SSH 风格的来源，无论是否存在一个同名的目录。HTTP API 也接受显式的
`kind: "path"`。文件系统检查属于本地来源解析的事，而不是选择来源类型。

git 来源只会通过 **`https://` 或 `ssh://`**（URL 或 `scp` 风格的
`git@host:owner/repo.git`）克隆，而且只从**允许的主机**克隆：默认是 `github.com`。
设置 `MUSELOOP_PLUGIN_ALLOWED_HOSTS` 为逗号分隔的主机名列表即可允许其他主机（例如
内部的 GitLab 或 CodeCommit 镜像）；该列表会替换默认值，所以若仍想要 `github.com`
就把它一并列上。条目是裸主机名，按大小写不敏感匹配：不带协议、端口或路径（像
`host:8443` 这样的条目匹配不到任何东西）。来源可以在允许的主机上指定任意端口。
其形态与用于 profile 下载的 `MUSELOOP_PROFILE_ALLOWED_HOSTS` 相同。

`file://`、`git://`、`http://` 以及诸如 `ext::` 的远程助手写法，都会在任何 `git`
进程启动之前被拒绝；携带查询串、片段或内嵌凭证的 URL，以及根本不是 git URL 的
位置（例如经 API 走到 git 分支的本地路径）同样如此。对于本机上的仓库，请改为把其
目录作为纯路径来源传入。与那项检查相独立地，museloop 运行的每个 `git` 都被钉死为
`GIT_ALLOW_PROTOCOL=https:ssh` 和 `http.followRedirects=false`，因此传输规则在 git
内部同样成立，允许的主机也无法把克隆重定向到白名单从未见过的某处（因此被改名的
仓库会以 git 自己的报错失败；请重新输入新位置）。

`pip`/`uv` 的需求写法对两种能干净映射到传输方式的形态是接受的，并会在克隆前重写：

| 你输入的 | museloop 克隆的 |
| --- | --- |
| `git+https://host/path` | `https://host/path` |
| `git+ssh://host/path` | `ssh://host/path` |

其他所有 `git+` 形态——`git+file://`、`git+git://`、`git+http://`，或裸的
`git+something`——都被**拒绝**，并在消息中指明这两种受支持的形态。否则 git 会把
`git+file` 当成某个远程助手的名字，并以
`fatal: remote helper 'git+file' aborted session` 失败。

同样的操作也可通过 HTTP API——`GET/POST /plugins`、`POST /plugins/validate`、
`DELETE /plugins/{name}`——以及 Web 界面的 **Plugins** 标签页使用。

> [!NOTE]
> 整个管理界面是**已构建但未发布**。需求 16.5 禁止它在 **M1** 未定期间触达最终
> 用户。M1 现在已决定，但发布是另一个由维护者决定的分级（graduation）事项，追踪于
> [#1393](https://github.com/musey168/museloop/issues/1393)（从 [#1244](https://github.com/musey168/museloop/issues/1244) 迁移而来）。在那之前，
> 该界面默认关闭并拒绝执行：`museloop plugin` 命令组以及全部四条 HTTP 路由都受
> `MUSELOOP_AGENT_PLUGINS_ENABLED` 环境变量门控（`1`/`true`/`yes`），未设置时路由
> 返回 404、命令组直接报错退出。Web 的 **Plugins** 标签页在构建期还额外被
> `web/src/featureFlags.ts` 里的 `PLUGINS_TAB_ENABLED` 关闭，四条 TUI 行被设为
> `Policy::Hidden`，并从命令面板中完全过滤掉。想在它分级之前试用该界面，导出这个
> 变量：
>
> ```bash
> export MUSELOOP_AGENT_PLUGINS_ENABLED=1
> ```
>
> 授权与该门控是分开的，且在其打开之后仍然生效：读取需要 `museloop:read` 或更高，
> 安装、validate 和移除需要 `museloop:write` 或 `museloop:admin`。

### 当会话仍存活时移除插件

有两个 provider——Kiro CLI 和 OpenCode——会在会话*进行中*从磁盘读取 `SKILL.md`，
而不是在启动时给它做快照。因此移除一个插件，可能会把一个技能从一个正在执行任务、
即将加载它的 agent 脚下抽走。

`museloop plugin remove` 会检查运行中的会话，如果有任何 profile 引用了该插件提供的
技能，就报告哪些会话和技能受影响，并请求确认。它**警告**但不拒绝——你可能确实想
让插件消失，而在任何长会话运行期间都阻止移除会让存储无法清理。`--yes` 在脚本化
使用中跳过提示。Web 界面在发出它的 `DELETE` 之前施加相同的关卡。

## 东西都放在哪

```text
~/.aws/museloop/
├── agent-plugins/<name>/         # the plugin's own bytes; museloop never modifies them
├── agent-plugin-data/<name>/     # persistent plugin data; survives updates
└── skills/                       # the global skill store (projection target)
```

两个目录都以 `0o700`（仅属主）创建。`agent-plugin-data/` 故意放在 `agent-plugins/`
*之外*：一次更新会整体替换插件的包字节，而规范要求持久化数据在此之后仍然存活。
`museloop plugin remove` 会保留它；`--purge-data` 会删除它。

## 插件技能如何送达你的 agent

插件的技能会以受管符号链接的形式**投影**进全局技能库：

```text
~/.aws/museloop/skills/<skill-name>
    -> ~/.aws/museloop/agent-plugins/<plugin>/skills/<skill-name>
```

这一单一机制通过每个 provider 已经在用的通路触达它们——运行时目录、Copilot 烘焙
进 `.agent.md` 的内容、Kiro 的 `skill://` glob，以及 OpenCode 的配置符号链接。详见
[Agent-plugin-provided skills](skills.md#agent-插件提供的技能) 以及冲突规则。

在无法创建符号链接的系统上（没有开发者模式或提权的 Windows），museloop 会退回
复制，并报告它这么做了。你可以在 `settings.json` 中用
`"skills": {"projection_mode": "copy"}` 把这一选择变为显式。

一次复制式投影会带一个 `.museloop-projection.json`，记录 museloop 所写字节的摘要
以及它所属的技能名，museloop 只有在两者都仍然成立时才会替换或移除这样的目录。
因此你原地编辑过的副本会被保留并报告，而不是被覆盖或清扫；被改到另一个名字的副本
不构成所有权；而在某个被投影技能名处的普通文件永不被移除。完整规则见
[Agent-plugin-provided skills](skills.md#agent-插件提供的技能)。

## 校验与会被报告的内容

每次安装和每次 `validate` 都会产出一份**发现项（findings）**报告，每一项都引用它
所执行的规范条款：

| 严重级别 | 含义 |
|---|---|
| `fatal` | 插件被拒绝。什么都不安装。 |
| `skipped` | 某个技能、组件类型或 server 条目被丢弃。其余仍然加载。 |

**插件永远不会拓宽某个 agent 的工具白名单。** 插件提供的 MCP server 只有在某个
agent 的 profile 指名它时才会送达该 agent——`"*"`、显式的 `@server-name`，或
`allowedTools` 中匹配的 glob。glob 会**大小写敏感**地与实际投递给该 agent 的 server
名匹配，所以 `@plugin-*` 会授予已投递的 `plugin-tools`，`@PLUGIN-*` 什么也授不了，
而不匹配任何已投递对象的模式也授不了任何东西。你在 profile 里自己声明的 server 仍
会自动被授予；只有插件提供的才被排除。

这是有意为之、且失败即关闭（fail-closed）。角色默认值按*名字*逐一枚举它们信任的
东西，而插件不会出现在任何角色默认值里——因此当你安装一个插件时，一个 `supervisor`
（`@museloop-mcp-server`、`fs_read`、`fs_list`，没有 `fs_write`、没有
`execute_bash`，正是为了让它必须委派）和一个 `reviewer`（只读）会保持它们被设计的
确切姿态。插件 server 遵守其他每个工具所遵守的同一条规则：出现在白名单里，否则
不运行。

代价是：刚装好的插件在你指名其 server 之前是**惰性的**。这是有意的取舍：你在场
完成了安装，而它取代的那种静默拓宽则完全不可见。要授予一个：

```yaml
allowedTools:
  - "fs_read"
  - "@plugin-tools"     # or "@plugin-*", or "*" for everything
```

`allowedTools` 和角色如何解析，见 [Tool restrictions](tool-restrictions.md)。

一个技能是按它的**整棵树**（而非仅顶层）来校验的，因为复制模式投影会复制整棵树。
一个解析到插件根之外（`skill.link_escapes_root`）的嵌套符号链接、一个目标缺失
（`skill.link_dangling`）的符号链接、一个形成环的目录符号链接
（`skill.link_cycle`），以及一个特殊文件比如 FIFO 或设备
（`skill.special_entry`），各自只跳过**那个技能**——它的兄弟和包内其余部分仍然安装。
一个自己就是符号链接、但*被包含*在根内的 `skills/<name>` 仍被允许，正如 §4.1 所要求。

`museloop plugin validate` 还会针对 museloop 的加载器并不强制执行的 Agent Skills
限制，测量每个已加载的技能：名字模式 `^[a-z0-9]+(-[a-z0-9]+)*$`
（`skill.name_pattern`）、名字至多 64 个字符（`skill.name_length`）、`description`
至多 1024 个字符（`skill.description_length`），以及 frontmatter 之后至多 500 行
的正文（`skill.body_length`）。每一项都是 `WARNING`：museloop 仍会加载并投递该
技能，退出状态不变，但另一个 Agent Skills 客户端可能会拒绝它。这些代码与
`museloop-agent-plugin-audit` 技能的校验器一致，后者把同样的情形报告为失败。

复制模式的投影会在一个暂存目录中拼装，再用一次重命名移动到位置，因此被投影的路径
永远只包含一棵完整的树。一次失败的复制不会留下任何东西：位于被投影路径处、没有
标记的内容，会与你亲手创建的技能无法区分，从而使每次重试都拒绝触碰它。暂存区放在
技能目录旁边而非其内部，因此任何指向技能目录的 glob 都无法观察到半成品复制。

MCP 缺陷的影响范围被限定在它实际使之无效的部分。**文档**层面的缺陷——不是对象、
`$schema` 缺失或不匹配、未知的顶层键、或一个不是对象的 `mcpServers`——会禁用该
插件的 MCP，因为已经没有格式良好的条目可保留了。**单个 server 条目**层面的缺陷会
跳过该条目并投递其兄弟条目，包仍然可加载，所以 `museloop plugin validate` 仍以 0
退出。每个逐条目代码（`mcp.server_invalid`、`mcp.url_invalid`、`mcp.url_insecure`、
`mcp.headers_invalid`、`mcp.cwd_unsupported`、`mcp.transport_unsupported`）都会在
安装和启动时被报告，而不是悄悄记日志——否则一个缺失的工具将不可见。
| `warning` | 已报告；没有东西被丢弃。 |
| `info` | 信息性。 |

失败是被刻意做得粒度化的。一个原本有效的插件里有一个坏掉的技能，会被跳过并报告，
而它的兄弟照常安装；`skills/` 目录缺失根本不是错误；而一个致命的清单问题会在
*任何组件加载之前*拒绝该插件，让你已安装的集合与之前逐字节完全相同。

校验永不触达网络。museloop 针对提交在它自己仓库里的 schema 字节进行校验，因为规范
禁止在加载插件时取回 schema——这也意味着被攻陷的 schema 主机无法改变 museloop 认为
什么是有效的。

schema pin 检查会把记录的来源 URL 以及每个 schema 的 URL/ID 与它们的精确规范值进行
比较，这与检查该 pin 的策略是否有文档记载是分开的。策略散文里提到的主机名不是一条
URL 校验规则。

## MCP server

一个插件可以在其 `plugin.json` 旁边的 `mcp.json` 中声明 MCP server。museloop 会
针对固定的 `mcp.schema.json` 校验它，把每个 server 映射进它内部的 MCP 配置，并把
结果合并进它安装的每个 agent profile 的 `mcpServers`——也就是每个 provider 原生
MCP 形态本就由其派生出的那个字典。因此一个已声明的 server 无需任何按 provider 的
额外工作，就能到达 Kiro 的 agent JSON 和 OpenCode 的 `opencode.json`。

### 哪些 provider 接收插件的 MCP server

| 时机 | Provider |
|---|---|
| **安装时**——写入一个 CLI 稍后读取的配置文件 | `kiro_cli`、`opencode_cli` |
| **启动时**——每次创建终端时重新计算 | `claude_code`、`codex`、`kimi_cli`、`cursor_cli`、`copilot_cli`、`antigravity_cli`、`omp`、`grok_cli`、`mcode`、`qwen_cli` |
| **从不**——该 provider 完全不构建 MCP 配置 | `hermes`、`mock_cli` |

最后一行是*被报告*的，而非静默的：为这些 provider 之一安装一个 agent，会发出
`mcp.provider_unsupported` 发现项，逐个指明不会到达的 server。只有 MCP 受影响——
插件的技能照常投递。

启动时投递是被重新计算而非持久化的，这是有意的：映射后的路径是绝对的
`${PLUGIN_ROOT}`/`${PLUGIN_DATA}` 展开，存储的副本一旦 `MUSELOOP_HOME_DIR` 移动、
或 `--force` 重装更换了根目录，就会立即过期。

上面的行是手工维护的，但*它们所描述的归类*是机器校验的：
`test_mcp_launch_delivery.py` 断言每个 `ProviderType` 值都恰好落入一个投递桶，
因此新增一个受支持的 provider 而不更新就无法通过测试。没有任何东西解析此表——
如果你改了代码，也请一并改这些行。

合并何时发生很重要，作为运维者也值得知道：

- **`museloop install <agent>`** 会拾取当时已安装的任何插件。
- **`museloop plugin add` / `museloop plugin remove`** 会重新实体化你已安装 agent
  的 provider 配置，使得插件的 server 无需逐个重装就能出现在你拥有的 agent 上，
  并在插件被移除时被撤回。这不是装饰性的：`mcpServers` 被写进每个 provider 的
  配置文件后从不被重新读取，因此一个被移除插件的 server 必须被*主动*从那些文件中
  拿掉——否则 provider 会一直尝试启动一个刚被移除操作从磁盘删掉的二进制。

"撤回"意味着什么取决于 provider 如何存储配置，而这种差异是有意的，而非不一致：

- **Kiro** 在每次刷新时整体重写 agent 自己的文件（`<name>.json`），所以一个被移除
  插件的 server 之后就是**缺席**的。
- **Copilot** 从不把插件 server 存进文件。它的 `<name>.agent.md` 只携带 agent 的
  名字、描述和提示，server 在每次启动终端时通过 `--additional-mcp-config` 传入，
  这正是上表把它列为启动时的原因。因此一个被移除插件的 server 在下一次启动时就
  缺席了。刷新仍会重写 `<name>.agent.md`，因为其提示中烘焙了技能目录。
- **OpenCode** 共享一个 museloop *原地*编辑的 `opencode.json`，而 museloop 绝不能
  删除一个它可能不拥有的键。因此一个被移除插件的 server 是**被禁用**
  （`"enabled": false`）而非删除：OpenCode 不会启动它，重装该插件会重新启用它。
  代价是这条被禁用的条目——连同它如今悬空的命令——会一直显示在
  `opencode mcp list` 中，直到你手动删除。museloop 现在会记录它写入的每个插件
  server 的指纹（见 [`opencode-cli.md`](opencode-cli.md)），但仍选择禁用而非裁剪
  被撤回的条目；基于该记录进行裁剪被追踪为一项后续工作。

server 名字的冲突方式与技能名一样，并按同类的规则解析，而非按时间先后。**你的
profile 已经声明的 server 总是胜出**——包括 museloop 自己的 `museloop-mcp-server`
——而插件中同名的条目会被丢弃并报告，而不是合并、改名或加前缀。两个插件争抢同一
个名字时，字典序最小的插件名胜出。改名会比丢弃更糟：插件自己的文档、以及它附带
的任何指名该 server 的技能，都会描述某个不再应答的东西。在 OpenCode 上，那个共享
的 `opencode.json` 还可能存有**你**手写的 server；museloop 在那里应用同一条规则，
丢弃插件 server 并报告，而不是覆盖一个它无法证明是自己放置的条目。

同样的克制也适用于 OpenCode 所需的按 agent 工具授予。museloop **合并进**
`agent.<id>.tools`，且只撤回它记录的、授予过的 `<servername>*` 键（记录在
`opencode.json` 旁的 `museloop-grants.json` 附带文件中），或它能放进自己插件存储
里的键——因此你在一个 museloop 安装的 agent 上设置的 `model`、`prompt` 或
`"bash": false` 会在每次安装、刷新和卸载后存续。确切规则见
[`opencode-cli.md`](opencode-cli.md)。

> **插件的 MCP server 是插件自己选定的命令，以你的用户权限在你的机器上运行。**
> museloop 只展开下面这两个占位符，把每个 server 的工作目录和 `./` 根起的命令
> 都留在插件自己的目录内，并对形似凭证的值发出警告——但它并不沙箱化该进程，也
> 做不到：一个 MCP server 本就是要干实事的。同意关卡是安装时打印的不受信任内容警告，
> 这正是为什么安装是一个显式动作、也正是 `museloop plugin validate` 存在的理由——
> 让你在安装前读到 `mcp.json`。museloop 自己仅限 localhost 的姿态不因此改变：
> 这里没有任何东西打开端口或接受远程连接。

**一个不可用的 `mcp.json` 会禁用该插件的 MCP，别的不受影响**——它的技能仍然安装
并投递。一个坏的 server 条目同样只使该条目无效；它的兄弟会加载。

会展开两个占位符，且只有这两个：

| 占位符 | 展开为 |
|---|---|
| `${PLUGIN_ROOT}` | 插件自己的目录 |
| `${PLUGIN_DATA}` | 插件的持久化数据目录 |

它们**只**在 `args` 元素、`env` 的*值*和 `cwd` 中展开——绝不在 `env` 键、
`command`、`url`、或头部名与头部值中展开。展开是单遍的：由替换引入的文本不会被
重新扫描，任何其他 `${...}` 都按原样保留。museloop 不对映射后的条目再做任何进一步
替换，因为规范禁止那样做。

有些条目会被拒绝，总是带有报告，绝不静默：

- **`command` 必须是单个 token。** 它永不被 shell 拆分。一个 `./` 根起的命令必须
  解析到插件根之内。
- **`env` 不得声明 `PLUGIN_ROOT` 或 `PLUGIN_DATA`。** museloop 在应用插件自己的
  `env` 之后自行提供这两者；试图覆盖它们的条目会被判定无效。
- **`cwd` 必须保持被包含**，在展开之后针对它所锚定的那个根进行检查。省略时，默认
  为插件根。它随后如何到达 agent 取决于目标 provider 的配置格式能表达什么，这是
  一个按 provider 而定的事实，而非某一条单一规则：

  | 投递方式 | Provider | 如何 |
  |---|---|---|
  | 原生字段 | `codex`、`antigravity_cli`、`opencode_cli`、`kimi_cli`、`qwen_cli` | 该格式记录了一个工作目录键，所以 museloop 直接写入它。Codex `mcp_servers.<id>.cwd` 和 Antigravity `cwd` 是有文档的；OpenCode 的 `McpLocalConfig.cwd`、FastMCP 的 `StdioMCPServer.cwd`（Kimi）、以及 Qwen 的 `MCPServerConfig.cwd` 都在各自的 schema 里。 |
  | `/bin/sh` 包装 | `grok_cli`、`mcode`、`kiro_cli`、`claude_code`、`cursor_cli`、`copilot_cli`、`omp` | 该格式**没有**工作目录键，于是命令变成 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"' museloop-cwd-shim <cwd> <command> <args…>`。`exec` 替换 shell，环境透传，参数边界因每个参数始终是独立的 argv 元素而得以保留。 |
  | 无可携带 | `hermes`、`mock_cli` | 它们根本不构建 MCP 配置，并已按 server 报告 `mcp.provider_unsupported`。 |

  每一行都在 2026-09-16 针对该厂商自己的 MCP 文档核对过。该表穷尽了 museloop 的
  所有 provider，且有测试断言这一点，因此新增的 provider 无法悄悄继承某项策略。
  只有 agent-plugin 条目会被包装——你自己在 profile 里写的 `cwd` 会原样透传。
- **本机无法满足的工作目录会被报告，而非忽略。** 在没有 `/bin/sh` 的主机上，包装型
  provider 的 stdio server 会以 `mcp.cwd_unsupported` 被跳过，而不是在错误的目录里
  启动；同一文档中的远程 server 不受影响。
- **远程 `url` 必须是 `https`，或指向 loopback 的 `http`。** 对任何其他主机的明文
  都被拒绝（`mcp.url_insecure`），因为选定该端点的是插件作者而非运维者。userinfo
  凭证、片段、非 HTTP 协议、以及缺失主机都作为 `mcp.url_invalid` 被拒绝。schema 的
  `format: uri` 无法表达其中任何一项——在 JSON Schema 中 `format` 是注解，不是断言。
- **头部名必须是 RFC 9110 token、头部值必须是可见 ASCII**（允许空格和制表符）；
  否则 `mcp.headers_invalid`。两个仅大小写不同的名字是同一字段被提供了两次，因此
  该条目被拒绝，而不是悄悄解析为序列化器碰巧保留的那一个。形似授权的*值*仍只是
  警告，且仍被投递。
- **目标 provider 无法承载的传输方式会被跳过**，而不是故障转移到另一种。当两种词汇
  只是名称不同时，名字会被翻译而非拒绝——Grok 把 `streamable-http` 写作它自己的
  `http`。
- **目标 provider 无法表达的 server 名会被跳过。** 规范并未对 `mcpServers` 键施加
  任何模式，但 provider 自己的配置格式可能会：MiniMax Code 只接受
  `^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$`，因此一个名为 `Acme` 的 server 会为该
  provider 被丢弃并报告，而正常投递给其他每个 provider。之所以报告而非透传，是因为
  MiniMax 的序列化器会在创建终端时*拒绝*这样的名字——透传它会让你损失掉该 agent，
  而不仅仅是一个工具。Codex 以其自己的形态 `^[A-Za-z0-9_-]+$` 应用同一规则，因为
  在那里名字会成为 `-c` 覆盖中 TOML 点分路径的一个片段：一个点会把条目嵌到错误的
  表下，provider 会在创建终端时抛错。在 Codex 上环境*键*不需要这样的规则——它们
  作为值侧的一个引号内联表写入，能表达规范允许的任何键。
- **形似凭证的 `env` 与 `headers` 值会被警告**，绝不阻断。规范禁止在那里放凭证；
  真实密钥请用 `museloop env` 和 museloop 的密钥关卡。

## museloop 自己的包

museloop 发布它自己的 agent 插件，这样任何兼容 Agent Plugins 的客户端都能驱动一个
museloop 会话、扩展 museloop、编写与审计一个 agent 插件，或在 museloop 上构建一个
AG-UI 客户端，而无需 museloop 专有的集成代码：

| 包 | 如果你是……就安装它 | 技能 | 还附带 |
|---|---|---|---|
| [`museloop`](../agent-plugin/museloop) | **一名运维者**，从另一个客户端驱动 museloop | `museloop-session-management`、`museloop-agent-routing`、`museloop-supervisor-protocols`、`museloop-worker-protocols` | `museloop-ops` MCP server |
| [`museloop-contributor`](../agent-plugin/museloop-contributor) | **一名贡献者**，扩展 museloop 本身 | `museloop-provider`、`museloop-event-plugin`、`museloop-contributing` | — |
| [`museloop-agent-plugin-lifecycle`](../agent-plugin/museloop-agent-plugin-lifecycle) | **一名作者**，编写新的 Agent Plugins 1.0.0 包或审计现有包 | `museloop-agent-plugin-creator`、`museloop-agent-plugin-audit` | — |
| [`museloop-ag-ui-builder`](../agent-plugin/museloop-ag-ui-builder)（名字暂定） | **一名构建者**，在 museloop 的 AG-UI 界面之上编写 UI 或客户端，针对 museloop 的 `main` | `agui-author` | — |

技能名就是安装后在 `~/.aws/museloop/skills/` 下会看到的文件夹名，这正是当其中某个
与你已有的技能冲突时，让冲突报告可读的东西。每个包都由
`scripts/build_agent_plugin.py` 从 museloop 自己的 `skills/` 目录生成，而
`make check-agent-plugin` 会在生成的包与之漂移时失败——所以这张表、这些包和已发布的
技能无法长期不一致。

每个包还携带一个小巧的 **Claude Code 兼容性叠加层**：`.claude-plugin/plugin.json`
（镜像 `plugin.json` 的名字、版本、描述和作者；作者来自 `PACKAGE_AUTHOR`，因为
`claude plugin validate --strict` 在没有它时会告警），以及——对于 `museloop`——
一个与 `mcp.json` 逐字节相同的 `.mcp.json`。Claude Code（以 2.1.226 验证）从标准
布局原样发现 `skills/`，但只从那两个文件读取身份与 MCP server；其他每个客户端都会
忽略点前缀的条目，而校验器只发现固定位置，因此该叠加层对符合 Agent Plugins 的
客户端不带来任何变化。它像每个其他包文件一样被生成并受漂移防护。

operator 包的 `mcp.json` 声明一个 server，`museloop-ops`，以
`uvx --from museloop==<version> museloop-ops-mcp-server` 启动——即
**会话外**的工具界面。会话内的 `museloop-mcp-server` 被有意不打包：它从一个外部
客户端并不拥有的 `MUSELOOP_TERMINAL_ID` 派生身份，因此其编排工具会在首次调用时
失败。版本被精确地 pin，构建拒绝写下一个尚未发布到 PyPI 的 pin。
`museloop-contributor` 完全不附带 `mcp.json`：编写技能通过宿主 agent 自己的工具
完成，不需要 museloop 运行时，所以 `uv` 和 `museloop-server` 前置条件对它不适用。
`museloop-agent-plugin-lifecycle` 也不附带 `mcp.json`：它的技能不需要 museloop
运行时，而审计技能的校验器是一个独立脚本，自带一份固定副本的 schema。
`museloop-ag-ui-builder` 也同样不附带：`agui-author` 教授发射侧的词汇（六个允许
列出的生成式 UI 组件，以及它们所搭载的 `CUSTOM` `museloop.generative_ui` 帧），
一个 agent 通过 museloop 已经给它的 `emit_ui` 工具发送这些内容。它记录的线上追踪
以及守护它的那些关卡存放在
[`examples/ag-ui/museloop-dojo`](../examples/ag-ui/museloop-dojo/README.md#recorded-trace-and-drift-checks)，
因为一个生成的包只可持有它的清单、文档和技能。

构建还会拒绝写下一个这样 pin：其已发布的 `museloop-ops-mcp-server` 没有为其 HTTP
请求设界；而它是通过**检查已发布的 sdist** 中每个 `requests.*` 调用点上的
`timeout=` 来判定的。不是靠比较某个版本下限：下限把"哪个发布版本包含该修复"编码成
一个有人必须在每次发布时移动的常量，而一个领先于每个已发布版本的集合会直接拒绝
合法的补丁发布。如果该产物无法被检查——PyPI 不可达、没有 sdist、模块被改名——构建
会*如实说明这一点*，而不是把该发布报告为无界。`--skip-publish-check` 会抑制这次
抓取连同发布探测，因此本地重建不需要网络。

由于 pin 滞后，`make check-agent-plugin` 按**已提交的包在构建时的那个版本**来校验
它们，而它唯一的版本约束是这个版本不*超前*于 `pyproject.toml`。发布时先在 `main`
上提升 `pyproject.toml`，然后 `regenerate-agent-plugin` 才重新 pin，在那个窗口里要求
相等，会因为一件并非错误的事情让 `main` 上和每个打开中的 PR 上的 CI 失败。该检查
覆盖的其他一切——任何生成字节的漂移、校验器发现项、白名单一致性、`mcp.json`
合规性——都不受影响。严格相等藏在 `--check --require-current-pin` 之后，由那个作业
在推送之后运行，因此一次被遗忘的重新 pin 仍会被抓到，只是不会在别人的 PR 上。

要在不移动 pin 的情况下编辑某个已打包技能后重建，运行
`make agent-plugin-keep-pin`（`scripts/build_agent_plugin.py --keep-committed-pin`）。
它按已提交包已经 pin 的那个版本来渲染每个包，不联系 PyPI，而当已提交的清单缺失、
不可读或彼此不一致时，它会拒绝并且什么都不写，逐个指明每个包及其版本。
`make agent-plugin` 按 `pyproject.toml` 的版本渲染，因而会移动 pin；那是发布作业的
步骤。当 `make check-agent-plugin` 无法判定已提交的 pin 时，它会先说明原因，再列出
随之而来的漂移。

```bash
# From a clone
museloop plugin add ./agent-plugin/museloop

# From GitHub, without cloning
museloop plugin add https://github.com/musey168/museloop --subdir agent-plugin/museloop
```

如果你想*使用*一个机群，就安装 `museloop`；如果你想*改变* museloop，就安装
`museloop-contributor`。把它们分开意味着每个包的技能都服务于一个故事，而不是让每个
外部 agent 都携带它永远不会执行的仓库开发指令。

两个包都由 `scripts/build_agent_plugin.py` 从 museloop 规范的 `skills/` 树生成并
提交，`make check-agent-plugin` 会在任何漂移时让 CI 失败。

> [!NOTE]
> `museloop-contributor` 这个名称以及 event 插件编写技能的打包名是暂定的，待维护者
> 决策 **M4**。

## 从市场安装

仓库根目录为每个能把仓库添加为市场的客户端都带一份市场目录，因此上面四个包无需
克隆任何东西、也无需启用 `MUSELOOP_AGENT_PLUGINS_ENABLED` 就能安装：

```sh
# Claude Code
/plugin marketplace add musey168/museloop
/plugin install museloop@museloop

# Codex
codex plugin marketplace add musey168/museloop
codex plugin add museloop@museloop
```

Claude Code 2.1.275 或更新版本还能一步安装，例如
`/plugin install museloop --marketplace musey168/museloop`。在更旧的版本上，使用上面
两条命令。Claude Code 的
[changelog](https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md) 把
会话内形态列在 2.1.275 下，把 shell 形态
`claude plugin install <plugin> --marketplace <source>` 列在 2.1.292 下。

实际跑过什么，以及在哪儿：

- 两步命令，在 shell 中作为 `claude plugin marketplace add ...` 和
  `claude plugin install ...`：Claude Code 2.1.328 和 Codex CLI 0.170.0，来自一个
  本地检出。
- 一步命令的 shell 形态，
  `claude plugin install museloop --marketplace musey168/museloop`，用一个空的
  主目录：Claude Code 2.1.332，来自 GitHub 仓库。它添加了 `museloop` 市场并安装了
  `museloop@museloop` 2.5.5。
- 两步斜杠形态，`/plugin marketplace add musey168/museloop`
  然后 `/plugin install museloop@museloop`，在一个空的配置目录下于 Claude Code
  提示符处输入：Claude Code 2.1.335，来自 GitHub 仓库。安装询问了作用域；用户
  作用域安装了 `museloop@museloop` 2.5.5。
- 未运行：会话内的 `/plugin install ... --marketplace` 形态，以及任何早于 2.1.328
  的 Claude Code，因此 2.1.275 这个下限依据的是 changelog。

这些目录是 `.claude-plugin/marketplace.json`（Claude Code）和
`.agents/plugins/marketplace.json`（Codex）。Agent Plugins 规范为每个插件只定义
一个清单、并不定义市场格式，因此需要每个客户端自己的文件。
`scripts/build_agent_plugin.py` 从与写每个包清单相同的包列表写出这两个，而
`make check-agent-plugin` 会在其中任一过期时失败。

**目录跟随 `main`**，而非某个发布标签。从 `musey168/museloop` 添加的市场接收到的是
`main` 的技能，包括 `museloop-ag-ui-builder`，它可能描述尚未发布的行为。包版本说明
的是最后 pin 了什么，而不是 `main` 里含了什么。

`museloop plugin add` 仍是跨每个 museloop provider 都可用的路线：它把包安装进
museloop 自己的技能库和 provider 配置，而这是客户端专有的市场做不到的。

## 在一个客户端里试用

有两条路线能到达客户端，它们值得区分开。**经由 museloop**——
`museloop plugin add` 然后 `museloop install`，把插件的技能和 MCP server 物化进你
为之安装的任何 provider。**直接在一个外部客户端里**——用该客户端自己的插件机制安装
该包，这正是让包可移植、而非 museloop 专有的原因。

下面的一切都从一个克隆开始：

```sh
museloop plugin validate ./agent-plugin/museloop     # loadable? skills named? mcp present?
museloop plugin add ./agent-plugin/museloop
```

### Kiro CLI——原生支持，两条路线皆可

Kiro 原生读取技能。`museloop install <profile> --provider kiro_cli` 会把 `skill://`
资源 glob 和 `museloop-ops` server 直接写进 agent JSON，因此该插件的四个技能和它的
MCP server 在启动时就被配置好：

```sh
museloop install developer --provider kiro_cli
# then inspect what museloop emitted:
#   $MUSELOOP_AGENTS_DIR/developer.json -> resources[] has skill:// globs,
#   mcpServers.museloop-ops has PLUGIN_ROOT/PLUGIN_DATA expanded to real paths,
#   allowedTools does NOT contain "@museloop-ops" -- see the grant rule below
```

**投递不等于授权，而这种区别是有意的。** 一个插件提供的 MCP server 会被配置进
profile，但 museloop **不会**把一个未指名它的 `allowedTools` 列表追加 `@<server>`。
按 issue #573 AC7，另一种做法更糟：`resolve_allowed_tools` 会给任何不是 `"*"` 的
白名单追加 `@<server>`，于是一次不相干的 `museloop plugin add` 就会静默拓宽每个受管
agent——包括那些其默认值正是为了*拒绝*而存在的角色。`supervisor` 是
`@museloop-mcp-server, fs_read, fs_list`，没有 `fs_write`、没有 `execute_bash`，
正是为了让那个席位必须委派；`reviewer` 同样被设计为只读。这条规则是失败即关闭的，
且不按角色特殊处理，因为角色默认值是按*名字*枚举它们信任的东西的。

运维者通过在 profile 的 `allowedTools` 中指名该 server 来选择加入：

```yaml
allowedTools:
  - "@builtin"
  - fs_read
  - "@museloop-ops"              # or a matching glob, or "*" — then it is granted
  - "@museloop-ops-mcp-server"   # what the operations server's own gate asks for
```

**那个 agent 运行在一个 museloop 终端里，所以它需要两个条目都写上**（#1062）。它们
回答两个不同的检查。`@museloop-ops` 按 server 被声明在其下的那个键来指名它，这是
museloop 和 provider 判断该 agent 是否可以看见其工具的方式。`@museloop-ops-mcp-server`
是 operations server 自己对一个已绑定终端要求的授予（除 `decisions_off` 之外的每个
工具皆如此）；该关卡读取的是固定选择器，而不是键，所以光有 `@museloop-ops` 会被
拒绝，报 `the calling terminal's allowed tools do not include '@museloop-ops-mcp-server'`。
`"*"` 覆盖两者。一个同时覆盖两个名字的 glob，比如 `"@museloop-ops*"`，能满足该关卡
以及 museloop 自己的 server 选择，但 museloop 会把该条目按原样传给 provider，所以要
依赖的是这两个显式条目。见
[Tool Restrictions](tool-restrictions.md#museloop-ops-mcp-server-单独门控运维控制面)。
一个在 museloop **之外**运行该插件的客户端没有 `MUSELOOP_TERMINAL_ID`，属于运维者
上下文，两者都不需要。

被接受的代价是：刚装好的插件的工具在未被指名之前是惰性的。这是可见的，因为运维者
刚跑过安装；它所取代的拓宽则是静默的。两半都由 dog-food 录制来断言（
[步骤 3 与 3b](#通过-dog-fooding-验证)）。

由于 Kiro power 原生支持安装 Agent Plugins，同一个目录也可以直接作为一个 power
安装——无需任何 museloop 专有的打包步骤。

### Claude Code——以 2.1.226 验证

Claude Code 原样发现标准的 `skills/` 布局，但只从 `.claude-plugin/plugin.json` 读取
包**身份**、只从根 `.mcp.json` 读取 **MCP server**。两者都被生成进每个包（见
[museloop 自己的包](#museloop-自己的包)），因此严格校验器通过：

```sh
claude plugin validate ./agent-plugin/museloop
```

通过 Claude Code 的市场流程安装它（命令见
[从市场安装](#从市场安装)），然后独立确认两件事：四个技能被发现，
以及 `museloop-ops` server 出现、其工具可调用。在没有 `museloop-server` 运行时，
一次工具调用会返回一个结构化错误，指明操作及原因，而不是挂起；启动一个之后，同一次
调用会返回真实数据：

```sh
museloop-server &                 # then, from the client, call museloop-ops list_sessions
                             # -> {"success": true, "sessions": [...]}
```

那个两态检查才是有用的——它证明该工具真的接到了本地 museloop，而不只是被注册了。

### Antigravity CLI，以及 Gemini 系客户端

Antigravity CLI 是一个 museloop provider，它通过**运行时提示注入**加 `load_skill`
MCP 工具接收技能，而不是通过读取技能目录（按 provider 的机制表见
[skills.md](skills.md)）：

```sh
museloop install developer --provider antigravity_cli
```

插件的技能经由 museloop 的投递到达它，因此不需要客户端侧的插件安装。对于任何接受
MCP server 配置的 Gemini 系或其他客户端，`agent-plugin/museloop/mcp.json` 就是要
复制的可移植声明——它就是标准定义的那个相同 `mcpServers` 形态，固定到一个已发布的
`museloop` 版本，因此不需要任何 museloop 专有的转换。

> 验证状态，直说：上面的 Kiro 路径和 Claude Code 路径都已针对真实客户端端到端演练过。
> Gemini 系/其他客户端的说明描述的是那些客户端所消费的可移植声明；它并不宣称每一个
> 这样的客户端都已被测试。

## 通过 dog-fooding 验证

安装那些包的流水线，由一个**带门控**的录制器针对它自身来演练：museloop 通过它自己
的 `museloop plugin` / `museloop install` 命令安装它自己的
[`museloop`](../agent-plugin/museloop) agent 插件，并在每一步断言结果。下面的 GIF
是捕获到的那次运行——但证据不是散文，**门控**才是：录制器只有断言脚本以 `0` 退出
并打印其 `PASS` 标记时才产出一个 GIF，因此一条回归的流水线无法产出一段全绿的录制。
CI 作业 `Agent Plugins dog-food (shift-left recording)` 在每次变更时运行它。

![museloop 通过它自己的流水线安装它自己的 museloop agent 插件，并断言每一步](media/agent-plugins-dogfood-demo.gif)

每一步断言什么，以及为什么它是承重的那一步：

1. **`museloop plugin validate`**——清单可加载，其四个已发布技能被命名，且
   `mcp_present` 带有 `museloop-ops` server。
2. **`museloop plugin add`**——每个技能被投影进技能库，作为一个符号链接，其目标
   解析进插件存储（断言的是链接目标，不是 `ls` 输出）。
3. **`museloop install … --provider kiro_cli`**——投递修复，端到端：agent JSON 携带
   `skill://` glob **以及**带有 `PLUGIN_ROOT`/`PLUGIN_DATA` 在 `env` 中展开为真实
   路径的 `museloop-ops`，且**没有** `x-museloop-pre-expanded` 标记泄漏。该 profile
   未指名任何 `allowedTools`，所以 `@museloop-ops` 在解析后的列表中**缺席**——失败
   即关闭规则，在它生效处断言。对一个*确实*声明了
   `allowedTools: ["@builtin", fs_read, "@museloop-ops", "@museloop-ops-mcp-server"]`
   的 profile 的第二次安装（步骤 3b）获得了该授予，因此录制证明了规则的两半而非
   一半。第二个条目是 operations server 的关卡在一个 museloop 终端里读取的那个
   （#1062）；该步骤断言它存活进入发出的列表。
4. **`museloop install … --provider opencode_cli`**——`opencode.json` 得到一个真实的
   布尔 `"enabled": true`；而在用户自己同名的条目上安装会**保留它并发出一个发现项**
   而非覆盖它。
5. **`museloop plugin remove museloop`**——跨 provider 移除：在重写后的
   Kiro/Copilot 配置中**缺席**；在 OpenCode 的共享配置上**被禁用**
   （`"enabled": false`）。那个选择加入的 profile 在移除过程中保留了运维者写入的
   `@museloop-ops` 条目——museloop 撤回的是它所配置的 server，而不是它从未写入的
   白名单条目。离线运行断言这些写出的形态；一个受实时门控的步骤还会经由
   `opencode mcp list` 和一个哨兵包装器观察到一个被禁用的条目被报告为 `disabled`，
   且**没有为它生成子进程**（以 OpenCode 1.18.15 验证）。

可运行的示例、离线对实时的断言矩阵、以及录制器，都在
[`examples/agent-plugins/agent-plugins-dogfood/`](../examples/agent-plugins/agent-plugins-dogfood/README.md)。

**`museloop-agent-plugin-lifecycle` 不在此录制的演练范围之内**，该录制只安装
`museloop`。它在 CI 中由 `make check-agent-plugin` 门控，且**由它自身携带的一个技能
来审计**：`museloop-agent-plugin-audit` 校验器，针对该包运行，在添加该包的那个提交上
报告了零致命、零跳过、零超限、零警告发现项。该审计不在 CI 中运行；需手动重跑。

```bash
uv run --script skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py ./agent-plugin/museloop-agent-plugin-lifecycle
```

在添加该包的那个提交上，它以 `0` 退出并以
`summary: 0 fatal, 0 skipped, 0 limit, 0 warning, 1 advisory; exit 0` 结尾。那条
advisory 是把清单的 description 列在将加载的技能旁边，审计器在每次读取清单时都会
打印它，供读者对照。对同一个包，
`MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate
./agent-plugin/museloop-agent-plugin-lifecycle --json` 报告 `"loadable": true` 且
无发现项，退出 `0`。

## 对 Agent Plugins 1.0.0 的合规性

本表把 Agent Plugins 1.0.0 中的每条客户端要求映射到实现它的 museloop 代码、以及
证明它的测试或语料用例。各行遵循
[客户端合规性清单](https://agent-plugins.org/client-implementers/conformance)
（21 项），章节号取自
[规范](https://agent-plugins.org/specification)。该清单是非规范性的，两者不一致时
以规范为准。面向客户端作者的指南是
[Implement an Agent Plugins client](https://agent-plugins.org/client-implementers/implement-an-agent-plugins-client)。
当 museloop 在某一项的不同部分上状态不同时，该清单项会被拆成多行。

Agent Plugins 项目的
[合规性套件](https://github.com/agentplugins/agent-plugins-conformance)并不认证客户端。
本表是 museloop 自己的记录。它指名的每个测试都将其行为钉在其行上；对于标记为
"未实现"的行，那是当前行为，而非要求。

状态：

- **已实现**：museloop 做到了，且该行指名证据。
- **委托**：museloop 不启动 MCP server。它把它们写进每个 provider 的配置或启动命令
  （见[哪些 provider 接收插件的 MCP server](#哪些-provider-接收插件的-mcp-server)），
  由 provider CLI 启动并连接它们。委托行是该 CLI 的运行时行为，museloop 的测试观察
  不到。
- **未实现**：规范要求它，而 museloop 没做。
- **不适用**：该要求约束的是本客户端之外的某个人。

代码路径相对于 `src/museloop/agent_plugins/`，行号以 `381d21a3` 为准。测试路径相对于
`test/agent_plugins/`。语料用例是 `fixtures/corpus/` 下的一个目录，
`test_conformance_corpus.py::test_corpus_case` 把它在 `fixtures/corpus/cases.json`
中的预期发现项作为一个精确集合来检查。

### 插件加载器

| # | 要求 | 规范 | 状态 | museloop 代码 | 由什么证明 |
|---|---|---|---|---|---|

| 1 | 从目录加载插件，并拒绝解析到根之外的包路径，包括经由符号链接 | §4.1、§11.1.1 | 已实现 | `validation.py:232` `validate_plugin`; `containment.py:48` `resolve_within_root`; `manifest.escapes_root` (`validation.py:328`), `skill.escapes_root`, `skill.link_escapes_root` (`:869`), `mcp.escapes_root` (`mcp_mapping.py:972`) | 语料 `skill-escapes-root`、`skill-symlink-inside-root`; `test_validation.py::TestTotalityOnHostileInputs::test_manifest_symlinked_outside_the_root`; `test_nested_containment.py::TestNestedLinksAreValidatedBeforeAnythingIsCopied::test_a_nested_link_to_an_external_file_skips_only_that_skill`; `test_mcp_mapping.py::TestLoadAndMap::test_an_mcp_json_symlinked_outside_the_root_is_refused` |
| 2 | 从 `$schema` 选取本地清单规则，且在加载时永不取回 schema | §5.2 | 已实现 | 随仓库携带、由 sha256 pin 在 `schemas/agent_plugins/1.0.0/PIN.json` 中的 schema；`validation.py:155` `_refuse_retrieval`; `manifest.schema_unsupported` (`:450`) | 语料 `manifest-unsupported-schema`; `test_schema_pin.py::TestOfflineValidation::test_valid_plugin_validates_with_sockets_blocked`, `::test_unknown_schema_is_rejected_offline_rather_than_fetched`; `test_schema_pin.py::TestRegistryRefusesRetrieval::test_remote_ref_resolution_is_refused` |
| 3 | 校验封闭的 `plugin.json` schema、必需的 `$schema` 与 `name`、以及名字约束 | §5.2、§5.3、§5.5 | 已实现 | `manifest.schema_missing` (`validation.py:434`); `_schema_findings` (`:524`)，报告 `manifest.invalid` 与 `manifest.name_invalid` (`:543`) | 语料 `manifest-missing-name`、`manifest-bad-name`; `test_validation.py::TestManifestFatality::test_missing_schema_field_is_fatal`, `::test_name_constraint_violations_are_fatal` |
| 4 | 报告并忽略未知的顶层字段 | §5.2 | 已实现 | `manifest.unknown_field` (`validation.py:511`) | 语料 `manifest-unknown-field`; `test_validation.py::TestManifestTolerances::test_unknown_top_level_field_is_a_warning_and_the_plugin_loads` |
| 5 | 忽略非对象的 `extensions`，并忽略未实现的命名空间而不校验其值 | §8.1、§11.1.3 | 已实现。museloop 不实现任何命名空间，所以每个格式良好的 `extensions` 成员都被不读取地丢弃 | `manifest.extensions_not_object` (`validation.py:493`); 对象值的 `extensions` 在 `:502` 处被丢弃 | 语料 `extensions-not-object`、`extensions-unimplemented-namespace`; `test_validation.py::TestManifestTolerances::test_extension_namespace_contents_are_never_validated` |
| 6 | 在发现任何组件之前拒绝其他致命的清单违规 | §5.2、§11.3.2 | 已实现 | `_validate_plugin_inner` (`validation.py:265`) 在 `_discover_skills` (`:580`) 和 `_map_mcp` (`:949`) 运行之前返回 | 语料 `manifest-missing`、`manifest-invalid-json`; `test_conformance_corpus.py::TestCanonicalExample::test_a_fatal_violation_rejects_before_any_component_loads` |

### 发现与隔离

| # | 要求 | 规范 | 状态 | museloop 代码 | 由什么证明 |
|---|---|---|---|---|---|
| 7 | 只从固定位置发现受支持的组件类型，技能只深入一层 | §6.1、§7.1 | 已实现 | 固定名 `skills` 与 `mcp.json` (`validation.py:72-73`); `_discover_skills` 只读直接子项 (`:624`) | 语料 `mcp-present`; `test_validation.py::TestComponentDiscovery::test_skill_discovery_is_not_recursive` |
| 8 | 把缺失的组件位置视为合法的缺席 | §6.2 | 已实现 | `_discover_skills` 与 `load_and_map` (`mcp_mapping.py:958`) 对缺席位置不返回发现项 | 语料 `skills-absent`; `test_validation.py::TestComponentDiscovery::test_missing_skills_directory_is_not_an_error` |
| 9a | 在各自的边界上隔离一个无效的组件类型、一个无效的技能和一个无效的 MCP 条目 | §6.2、§7.1、§7.2.2、§11.3.3 | 已实现 | `skills.not_a_directory` (`validation.py:612`); `skill.missing_skill_md` (`:677`); `skill.invalid` (`:699`); `mcp.not_a_file` (`mcp_mapping.py:990`); `mcp.invalid_json` (`:1007`); `mcp.server_invalid` (`:681`) | 语料 `skills-not-a-directory`、`skill-invalid-sibling`、`skill-missing-skill-md`、`mcp-invalid`; `test_validation.py::test_property_sibling_independence`; `test_validation.py::TestMcpComponentDiscovery::test_mcp_json_that_is_a_directory_is_skipped` |
| 9b | 跳过违反 Agent Skills 限制的技能：名字模式、64 字符的名字、1024 字符的 description、以及 500 行的正文 | §7.1 | **未实现**。museloop 把每一项报告为 `WARNING` 且仍加载该技能。是否强制它们是一个待定的维护者问题 | `agent_skills_limit_violations` (`src/museloop/utils/skills.py:232`，在 `agent_plugins/` 之外)，在 `validation.py:719` 报告 | `test_skill_limits.py::TestEachLimit::test_a_broken_limit_is_a_warning_and_the_skill_still_loads`，它钉住了当前不强制这一行为 |
| 10 | 忽略不支持的组件类型，并至少支持技能或 MCP server 之一 | §7、§11.1.8、§11.3.1 | 已实现。museloop 两者都支持 | 发现只读取那两个固定位置 (`validation.py:72-73`)，因此包内其他东西都不会被读取 | 支持：`test_validation.py::TestHappyPath::test_skills_are_discovered`、`test_validation.py::TestMcpComponentDiscovery::test_a_valid_mcp_json_is_mapped`。没有测试放置一个不支持的组件目录（例如一个客户端扩展目录）并检查它被忽略 |

### MCP 支持

| # | 要求 | 规范 | 状态 | museloop 代码 | 由什么证明 |
|---|---|---|---|---|---|
| 11 | 至少支持 stdio 与 Streamable HTTP 之一 | §7.2.1（传输支持） | 已实现，按 provider 而定。八个 provider 承载 stdio、Streamable HTTP 与 SSE；`opencode_cli`、`codex`、`antigravity_cli` 和 `qwen_cli` 只承载 stdio；`hermes` 与 `mock_cli` 没有 MCP 路径，作为 `mcp.provider_unsupported` 报告 | `PROVIDER_TRANSPORTS` (`mcp_mapping.py:103`) | `test_mcp_launch_delivery.py::TestEveryDeliveringProviderIsCovered::test_every_provider_type_has_a_transport_row`; `test_mcp_mapping.py::TestTransportMatrix::test_http_transports_map_for_providers_that_carry_them`, `::test_a_provider_with_no_mcp_path_reports_provider_unsupported` |
| 12 | 使用每个条目声明的传输方式进行初次连接尝试 | §7.2.1（传输支持） | 委托。museloop 从不替换传输方式：不支持的就以 `mcp.transport_unsupported` 跳过（`mcp_mapping.py:771`，§7.2.2 规则 4）。连接尝试是 provider CLI 的事 | `_map_entry` (`mcp_mapping.py:719`) | museloop 的那一半：`test_mcp_mapping.py::TestTransportMatrix::test_an_unsupported_transport_is_skipped_not_substituted`; `test_mcp_launch_delivery.py::TestKimiCarriesTheDeclaredTransport::test_an_sse_plugin_server_reaches_kimi_as_transport_sse` |
| 13 | 独立地校验封闭的顶层 `mcp.json` 与每个 server 条目 | §7.2.1、§7.2.2 | 已实现 | `_document_errors` (`mcp_mapping.py:626`); `_server_errors` (`:646`) | 语料 `mcp-invalid`; `test_mcp_mapping.py::TestTheDocumentEntryBoundary::test_one_invalid_server_does_not_drop_its_valid_siblings`; `::TestDocumentLevelFailures::test_an_unknown_top_level_key_still_disables_mcp` |
| 14a | 把 stdio 的 `command` 保持为单个 token，永不拆分或展开占位符，并对插件根解析 `./` 命令 | §7.2.1（stdio） | 已实现 | `_map_stdio` (`mcp_mapping.py:816`); `mcp.command_invalid` (`:835`); `mcp.command_escapes_root` (`:849`) | `test_mcp_mapping.py::TestCommandIsOneToken::test_a_command_with_spaces_is_not_split`, `::test_a_command_is_never_placeholder_expanded`, `::test_a_dot_rooted_command_is_resolved_inside_the_plugin`, `::test_a_dot_rooted_command_escaping_the_root_is_skipped` |
| 14b | 用平台的可执行文件搜索解析裸 `command` | §7.2.1（stdio） | 委托。museloop 原样透传一个裸名，由生成该 server 的 provider CLI 解析它 | `_map_stdio` (`mcp_mapping.py:860`) | museloop 的那一半：`test_mcp_mapping.py::TestCommandIsOneToken::test_a_bare_command_passes_through_untouched` |
| 15a | 提供一个专用的、可写的、能在插件更新后存活的 `PLUGIN_DATA` 目录 | §9.1 | 已实现。安装时以仅属主（`0o700`）创建，被 `museloop plugin add --force` 保留，除非 purge 否则移除时保留 | `installer.py:198`; `store.py:122` `plugin_data_dir` | `test_installer.py::TestInstallHappyPath::test_install_creates_the_plugin_data_directory`; `test_store.py::TestPluginDataSurvivesUpdates::test_data_survives_a_publish_over_an_existing_name`; `test_install_ordering.py::TestDataDirectoryPrecedesPublish::test_reinstalling_preserves_existing_plugin_data`; `test_store.py::TestPermissions::test_store_directories_are_owner_only` |
| 15b | 在配置的 `env` 之后设置 `PLUGIN_ROOT` 与 `PLUGIN_DATA`，并使声明任一名字的条目无效 | §9.1、§9.2 | 已实现，在 museloop 写入的 server 配置中 | `mcp.env_reserved_key` (`mcp_mapping.py:876`); 两个名字最后设置 (`:915-917`) | `test_mcp_mapping.py::TestMuseloopSuppliedEnv::test_plugin_root_and_data_are_injected`, `::test_a_plugin_declaring_a_reserved_key_invalidates_that_entry` |
| 15c | 用叠加在基础环境之上的那个 `env` 启动子进程 | §9.1 | 委托。provider CLI 选择基础环境并启动进程。museloop 尚未追踪每个 provider 的 spawn 路径 | n/a | 无 |
| 16 | 只展开 `${PLUGIN_ROOT}` 与 `${PLUGIN_DATA}`，单遍，只在 `args`、`env` 值与 `cwd` 中 | §9.2、§11.1.6 | 已实现 | `expand_placeholders` (`mcp_mapping.py:275`)，在 `_map_stdio` 中只为 `args`、`env` 值与 `cwd` 调用 | `test_mcp_mapping.py::TestExpansionTargets::test_args_elements_are_expanded`, `::test_env_values_are_expanded_but_keys_are_not`, `::test_a_url_is_never_expanded`, `::test_header_names_and_values_are_never_expanded`; `test_mcp_mapping.py::test_property_only_the_two_placeholders_are_replaced`, `::test_property_expansion_is_single_pass`; `test_mcp_delivery.py::TestTheRealSeam::test_an_unrelated_placeholder_stays_literal_in_the_provider_config` |
| 17a | 把 `cwd` 默认为插件根；只接受 `./`、`${PLUGIN_ROOT}` 或 `${PLUGIN_DATA}` 根起的形态；展开后对每一个进行包含检查 | §7.2.1（stdio）、§11.1.7 | 已实现。没有原生 `cwd` 键的 provider 会得到一个 `/bin/sh -c 'cd …'` 包装器，或在缺少 `/bin/sh` 处以 `mcp.cwd_unsupported` 跳过该条目 | 默认在 `mcp_mapping.py:891-893`; 包含检查 `mcp.cwd_escapes_root` (`:903`); 形态即固定 `mcp.schema.json` 里的 `cwd` 模式，由 `_server_errors` 逐条目执行 | `test_mcp_mapping.py::TestExpansionTargets::test_cwd_defaults_to_the_plugin_root`, `::test_cwd_is_expanded_and_contained`, `::test_a_plugin_data_rooted_cwd_is_checked_against_plugin_data`; `::TestPerEntryIsolation::test_a_bad_cwd_invalidates_only_that_entry`; `::TestCwdShim::test_the_shim_rewrites_command_and_args_and_drops_cwd`; `::TestCwdUnavailable::test_stdio_entries_are_skipped_and_remote_siblings_still_map`。没有测试放置其它形态的 `cwd`，例如裸的 `data` |
| 17b | 远程 `url`：绝对 HTTP 或 HTTPS，无用户信息或片段，loopback 外用 HTTPS，永不展开 | §7.2.1（Streamable HTTP） | 已实现 | `_remote_url_findings` (`mcp_mapping.py:495`); `mcp.url_invalid` (`:506`); `mcp.url_insecure` (`:545`) | `test_mcp_mapping.py::TestRemoteUrlSemantics::test_cleartext_http_is_refused_off_loopback`, `::test_cleartext_http_is_allowed_on_loopback`, `::test_a_structurally_prohibited_url_is_refused` |
| 17c | 头部：合法的 HTTP 字段，无名字以不同大小写重复，永不展开 | §7.2.1（Streamable HTTP） | 已实现 | `_header_findings` (`mcp_mapping.py:552`) | `test_mcp_mapping.py::TestRemoteHeaderSemantics::test_an_invalid_header_refuses_only_that_entry`, `::test_names_differing_only_in_case_are_a_conflict` |
| 17d | 未经用户授权，永不把配置的头部通过重定向或 SSE 端点事件转发到另一个源 | §7.2.1（Streamable HTTP） | 委托。provider CLI 发起 HTTP 连接 | n/a | 无 |
| 18 | 在一个独立的 MCP server 启动、连接、认证或完成握手失败之后，继续加载 | §7.2.2 规则 5、§11.3.3 | 委托。这些失败发生在 provider CLI 中。museloop 在配置时的隔离是第 13 行 | n/a | 无 |

### 版本管理

| # | 要求 | 规范 | 状态 | museloop 代码 | 由什么证明 |
|---|---|---|---|---|---|
| 19 | 要求 `mcp.json` 瞄准与 `plugin.json` 相同的规范版本；不匹配只禁用 MCP | §10.1、§7.2.2 规则 2 | 已实现。museloop 只 pin 一个版本 1.0.0，因此瞄准另一版本的 `mcp.json` 会先被不支持的 schema 检查抓到，并报告为 `mcp.schema_unsupported`。相等检查覆盖未来第二个受支持的版本 | `mcp.schema_unsupported` (`mcp_mapping.py:361`); `mcp.schema_version_mismatch` (`:379`) | `test_validation.py::TestMcpComponentDiscovery::test_a_version_mismatched_mcp_json_disables_mcp`; `test_mcp_mapping.py::TestDocumentLevelFailures::test_a_version_mismatch_with_plugin_json_disables_mcp` |
| 20 | 永不把已发布的规范 schema 标识符重新指派给不同的内容 | §10.1 | 不适用。这约束的是规范的发布者。在客户端侧，museloop pin 住它构建时所依据的字节，并在它们漂移时让构建失败 | `schemas/agent_plugins/1.0.0/PIN.json` | `test_schema_pin.py::TestPinIntegrity::test_vendored_bytes_hash_to_the_recorded_value`; `::TestDriftGuard::test_check_fails_on_a_hash_mismatch` |
| 21 | 让插件在客户端的兼容策略下继续瞄准较旧的版本 | §10.1 | 已实现。museloop 的策略是只支持 1.0.0（唯一已发布的版本），任何其他版本都以 `manifest.schema_unsupported` 拒绝 | `validation.py:450` | `test_validation.py::TestManifestFatality::test_unrecognized_schema_version_is_fatal_and_names_the_pin` |

有两项要求落在清单之外、且已在上面覆盖：默认工作目录（§11.1.7）是第 17a 行，
扩展目录规则（§8.2）只适用于客户端所实现的某个命名空间，而 museloop 一个都不实现。

## 安全姿态，直说

- **没有信任模型。** 安装一个插件等同于运行来自其来源的不受信任代码与内容。没有
  签名，也没有来源检查。
- **提示注入是主要的暴露面。** 插件技能内容会流入 agent 的系统提示。这并不新鲜——
  `extra_skill_dirs` 本就接纳第三方技能内容——但安装一个插件是一条命令，而不是一次
  深思熟虑的设置编辑。`museloop plugin list` 显示每个技能由哪个插件贡献，因此来源
  总是可回溯的。
- **路径是被包含的。** 插件引用的每条路径都用 realpath 解析，并限定在该插件自己的
  根内。一个目标解析到根内的符号链接被允许；一个逃逸出去的则被拒绝，无论其字面
  路径长什么样。
- **包数据中没有密钥。** 规范禁止在 MCP `env` 与 `headers` 中放凭证。当一个值形似
  凭证时 museloop 会警告，并不把它当作受支持的机制。请改用 `museloop env` 和
  museloop 的密钥关卡。
- **插件的 MCP 工具不会被自动授权。** 安装一个插件会把它的 MCP server 配置进受管
  profile，但**不会**把一个未指名它的 `allowedTools` 列表追加 `@<server>`，因此
  `museloop plugin add` 无法拓宽那些设计上就拒绝的角色。指名该 server（或匹配的
  glob，或 `"*"`）是运维者的选择加入——见
  [Kiro CLI](#kiro-cli原生支持两条路线皆可)。
- **加载时不取回 schema。** 只用 pin 住的字节。

## 另见

- [Skills](skills.md)——agent 插件所投递进的技能系统
- [Event Plugins](plugins.md)——museloop 的*另一个*、互不相关的插件系统
- [Agent Plugins 1.0.0 specification](https://agent-plugins.org/specification)
