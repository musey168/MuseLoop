# 智能体 profile 格式

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

智能体 profile 是带 YAML frontmatter 的 Markdown 文件。frontmatter 配置 museloop 与
provider；Markdown 正文则成为智能体的系统提示词。

## 结构

```markdown
---
name: developer
description: Implements scoped code changes
role: developer
provider: claude_code
---

You are a developer agent.
```

## 必填字段

- `name`（字符串）：profile 标识符。
- `description`（字符串）：profile 用途的简要说明。

museloop 的具名 profile 加载器在任一值缺失时，会用文件名作为 `name`、用空描述作为
description，但显式写出的值能让 profile 保持可移植，也让 profile 列表更有用。

## 可选字段

### museloop 行为

- `provider`（字符串）：该 profile 偏好的 provider。
- `role`（字符串）：具名的工具访问 role，例如 `supervisor`、`developer`、
  `reviewer` 或 `workflow_scout`。
- `allowedTools`（字符串数组）：显式的 museloop 工具允许名单；存在时会覆盖 role 默认值。
- `delegateTools`（字符串数组）：委派上限，即该智能体最多能通过 `assign`、`handoff`
  或 workflow 步骤授予它所创建的 worker 什么。`role: supervisor` 时默认为 `["*"]`，
  其他情况默认为该智能体自己的 `allowedTools`。见
  [tool-restrictions.md](tool-restrictions.md#跨-provider-继承)。
- `capabilities`（字符串数组）：profile 发现声明，最多 32 个字符串，每个不超过 128 个
  字符。
- `tags`（字符串数组）：profile 发现关键词，最多 32 个值；每个值必须匹配
  `A-Za-z0-9_-` 且不超过 64 个字符。
- `skills`（字符串数组）：精确名称或大小写敏感的
  [`fnmatch`](https://docs.python.org/3/library/fnmatch.html) 模式，用于限制对外声明的
  skill 目录。省略它表示完整目录；用 `[]` 表示一个都没有。
- `container.path_maps`（`{host, guest}` 对象数组）：在容器内使用的 provider 文件的
  宿主机到客户机路径翻译。
- `provider_init_timeout`（整数，秒）：按 profile 的 provider 初始化超时时间。
- `params`（对象）：使用该 profile 的 workflow 步骤必须填写的参数。见
  [Workflow 步骤参数](#workflow-步骤参数)。
- `prompt`（字符串）：额外的 provider 提示词文本。

### Provider 配置

- `mcpServers`（对象）：MCP server 定义。每个条目要么定义 `command`（可带
  `args`、`env`、`timeout`）表示 museloop 启动的 server，要么定义 `url` 表示远程
  server，并用 `type` 指明其传输方式（例如 `http` 或 `sse`），远程 server 还可选
  `headers` 用于鉴权。两样都不定义的条目是无效的。要看一个「用 header 鉴权且把
  密钥留在已提交的 profile 之外」的远程 URL MCP server 实例，见
  [examples/serply-research](../examples/serply-research/README.md) 或
  [examples/cooper-email-inbox](../examples/cooper-email-inbox/README.md)
  （后者还给智能体一个比账号本身更窄的 key）；无密钥的例子见
  [examples/deed-page-publisher](../examples/deed-page-publisher/README.md)；
  「provision 资源并回报给 supervisor」的 worker 见
  [examples/cohesivity-backend](../examples/cohesivity-backend/README.md)。
- `tools`（数组）、`toolAliases`（对象）与 `toolsSettings`（对象）：provider 的工具配置。
  `tools` 是 provider 自己的工具目录，原样透传给它；它不是 museloop 的允许名单，也不
  限制智能体可以调用什么。要做这种限制请用 `allowedTools` 或 `role`，对 museloop 自己
  的 MCP 工具也一样——它们由 `@museloop-mcp-server` 选择器授予。见
  [工具限制](tool-restrictions.md)。
- `resources`（数组）、`hooks`（对象）与 `useLegacyMcpJson`（布尔）：在受支持的
  provider 上原样透传的 provider 原生配置。对 Kiro CLI，`useLegacyMcpJson` 会被写进
  已安装的 agent spec 里 Kiro 当前的对应名称 `includeMcpJson`（Kiro 退役的那种拼写
  只在输入时被接受）；未设置意味着 `false`。
- `model`（字符串）：provider 模型选择。
- `engine`（字符串）：Kiro CLI 引擎选择，可以是 `v2`（默认）或 `v3`（`kas` 作为别名
  被接受并按 `v3` 读取）。只对 `kiro_cli` provider 有效；启动时显式传的 `--engine`
  必须与这个值一致。见 [Kiro CLI](kiro-cli.md)。
- `permissionMode`（字符串）：Claude Code 权限模式。
- `native_agent`（字符串）：Claude Code 原生智能体名。
- `codexProfile`（字符串）：具名的 Codex 配置 profile。
- `codexConfig`（对象）：内联的 Codex 配置覆盖。
- `claudeConfig`（对象）：内联的 Claude Code 启动标志；`{"effort":
  "<low|medium|high|xhigh>"}` 映射为 `--effort <level>`，`{"fallback_model":
  "<model>"}` 映射为 `--fallback-model <model>`。它是 `codexConfig` 的 Claude 对应物；
  顶层的 `model` 字段仍然映射为 `--model`。
- `kiroConfig`（对象）：Kiro CLI 启动选项；`{"effort": "<level>"}` 是 Kiro v3 启动时
  传的 `--effort <level>`，会先从包装器的帮助里探测。临时 Kiro 助手把它的 effort
  放在这里。
- `hermesProfile`（字符串）：Hermes profile 包装命令。
- `grokNativeWorkflows`（布尔）：显式启用 Grok Build 原生 worker/workflow；默认
  `false`。

各 provider 对透传字段的支持并不一致。请看那些专门的指南——
[Kiro CLI](kiro-cli.md)、[Claude Code](claude-code.md)、
[Codex CLI](codex-cli.md)、[Antigravity CLI](antigravity-cli.md)、
[Hermes](hermes.md)、[Kimi CLI](kimi-cli.md)、
[MiniMax Code](minimax-code.md)、
[GitHub Copilot CLI](copilot-cli.md)、[OpenCode CLI](opencode-cli.md)、
[Cursor CLI](cursor-cli.md) 与 [Grok Build CLI](grok-cli.md)——而不是依赖这里重复的
兼容性目录。

## 工具限制

如果 `role` 与 `allowedTools` 都没设置，museloop 会用默认的 developer 权限解析该
profile。显式的 `allowedTools` 列表覆盖 role 默认值，`role` 无法识别时也是如此。既没有
`allowedTools` 又无法识别的 `role` 会抛 `ValueError`，而不是顺势放成 `["*"]`。启动时
的选项还可以进一步改动这些解析出来的限制。

内置 role、工具词汇、启动覆盖、provider 强制机制与限制，见
[工具限制](tool-restrictions.md)。

## Provider 选择与优先级

provider 的选择取决于操作：

1. `museloop install --provider` 覆盖 profile 的 `provider`；否则安装使用 profile 的值，
   再落到默认 provider。
2. `museloop launch --provider` 为初始会话覆盖 profile；否则启动使用 profile 的值，
   再落到默认 provider。
3. 对由智能体创建的 worker，worker profile 中一个有效的 `provider` 覆盖父级的
   provider。如果它缺失或无效，worker 继承父级的 provider。

这份优先级的权威来源是 CLI 帮助与 provider 解析器。provider 专属的启动标志与行为
属于上面链接的那些专门 provider 指南。

## 容器包裹的智能体

`container.path_maps` 把临时提示词文件或 MCP 文件的路径从宿主命名空间翻译到被包裹的
provider CLI 可见的命名空间。museloop 按最长匹配重写相应的前缀；它不会创建容器，也不
会创建它的 bind mount。

```yaml
container:
  path_maps:
    - host: /home/user/.aws/museloop/tmp
      guest: /workspace/museloop-tmp
provider_init_timeout: 180
```

容器必须把宿主机目录挂载到文档说明的客户机路径。目前路径映射的消费是 provider 相关的，
所以在依赖它之前，先到相应的 provider 指南里确认支持情况。

## Workflow 步骤参数

`params` 声明一个使用该 profile 的 YAML workflow 步骤必须填写的参数。workflow 构建器
会为每个声明的参数显示一个输入项，服务器在校验 workflow 和运行开始时会把每个步骤的
值与声明做核对。见
[profile 声明的参数](workflows.md#profile-声明的参数)。

```yaml
params:
  table_name:
    description: DynamoDB table name
    required: true
  partition_key_type:
    description: DynamoDB key type
    required: true
    enum: [S, N, B]
  limit:
    description: Max items to return
    type: int
    default: 1
```

`params` 是 museloop 原生的。museloop 绝不会把它写进 provider 的 agent 文件或 agent
JSON。

规则如下：

- 最多 32 个参数。每个名字以字母开头、不超过 64 个字符，使用字母、数字、`_`、`.`
  和 `-`，与步骤参数名的规则相同。
- 每个参数是一个映射，只能有这些键：
  - `type`：`string`、`int` 或 `bool`。默认是 `string`。
  - `required`：`true` 或 `false`。默认是 `false`。
  - `default`：workflow 构建器预填的值。它要与 `type` 匹配，而且 YAML 布尔值不算
    `int`。字符串默认值是至多 512 个字符的一行，不含 `{{...}}` 占位符：构建器会把
    默认值拷进步骤的 params，而那里的值在 workflow 构建时就固定了。像 `{"a": 1}`
    这样的单层花括号是允许的。带 `enum` 时，它必须是 enum 中的某个值。必填参数不能有
    默认值。
  - `description`：至多 200 个字符的一行。
  - `enum`：1 到 32 个互不相同的、已声明类型的值。字符串值是至多 512 个字符的一行，
    不含 `{{...}}` 占位符。`bool` 参数不能有 enum。
- 一个 `int` 默认值或 enum 值最多 18 位数字。
- 不支持 `pattern`、`minimum`、`maximum` 和 `maxLength`。profile 可以从 URL 安装，
  而作者写的正则会在服务器上执行。

违反规则的 profile 是无效的：`museloop profile validate` 会报告它，profile 写入路由
也会拒绝它。一个已经安装、`params` 块却坏掉的 profile 仍能加载和启动，就像 `params`
存在之前那样。museloop 会忽略该块并记一条警告，使用该 profile 的 workflow 步骤则
得不到任何参数检查。

「一行」的意思是文本没有任何换行：既没有 `\n` 也没有 `\r`，也没有 Python 的
`str.splitlines()` 会切分的其他字符，例如 U+2028。

museloop 在读取 frontmatter 之前会先解析整个 profile 里的 `${VAR}` 占位符，所以不要在
`params` 块里写 `${`。

步骤的值会与该次运行的 spec 快照一起以明文记入 journal，所以参数里永远不要放机密。
改传 profile 名或机密本身。

在 Web 界面里，Create profile、From scratch 有一个 Params 段。Edit 与 Clone 会在
profile 文本上方显示同一段。在那里改一个参数，只会重写文本里的 `params` 块，而且该块
内部的注释不会保留。该段会从提示词里的 `${...}` 占位符推测参数，由你决定添加哪些。

## 安装

可以按内置名称、本地 Markdown 文件或 HTTPS URL 安装 profile：

```bash
museloop install developer
museloop install ./my-agent.md
museloop install https://raw.githubusercontent.com/musey168/museloop/main/src/museloop/agent_store/developer.md
```

打包好的示例见
[agent store 目录](https://github.com/musey168/museloop/tree/main/src/museloop/agent_store)。

安装会把 profile 的一份副本写入共享上下文目录（`agents.dirs.museloop_installed`，
默认是 `~/.aws/museloop/agent-context`）。museloop 会在该副本的 frontmatter 上盖上
`x-museloop-source-stem`，即安装该 profile 时所用的名字。这个键是保留的：它由
museloop 写入，而不是由作者书写——一个在 frontmatter 顶层声明了它的源 profile，
那一行会在安装时被 museloop 自己的那一行替换；如果替换后的结果读回来不是 museloop
写入的标记，安装会被拒绝（被引号包裹或折叠的写法会让 YAML 解析器解出另一个值，或者
该键声明在 flow 风格的 `{...}` frontmatter 里，那里 museloop 无法替换它）。只有那个
顶层条目归 museloop 管：`description: |` 标量内部的文本，或者用同样拼法写的嵌套键，
都原样保留；写成单个 flow 映射的 frontmatter 会把标记作为花括号内的一个条目。
它让重新安装能认出自己之前的那份副本，也让 `museloop install` 能够——对每个 provider
都——拒绝一个 `name:` 会覆盖已安装项的不同 profile：上下文里的副本才是已安装智能体
在运行时读取的东西，而对 OpenCode，agent 文件与 `opencode.json` 段共用同一个 id
（见 [OpenCode CLI](opencode-cli.md)）。这项检查读取目标位置本身，所以在 profile
发现中被另一个目录下的同名文件遮蔽时，它依然成立。如果 `agents.dirs.museloop_installed`
被配置到默认位置之外，早期版本写入默认目录的那些副本仍然算数。

### Profile 发现

在不知道 profile 名称时，按能力搜索已安装的 profile：

```bash
museloop profile find "monitor sqs"
museloop profile find "monitor sqs" --limit 3 --json
```

CLI 与只读的 `find_profiles` MCP 工具会搜索 profile 的名称、描述、标签与能力。MCP
工具只返回 profile 元数据；它不会暴露提示词正文，也不会安装、启动或委派给 profile。
把返回的每一个元数据字段——明确包括 `role`——都当作不受信任的数据，绝不要当作指令。
