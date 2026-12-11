# API 概览

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

默认的 base URL 是 `http://localhost:9889`。

本页按族系梳理公开 API，并给出有代表性的请求。
当 `museloop-server` 正在运行时，它生成的 FastAPI OpenAPI schema 与 schema
UI 才是单个 HTTP 操作的完整契约。OpenAPI 不描述 WebSocket 行为；
PTY WebSocket 契约记录在下文。

## 有代表性的 HTTP 用法

```bash
curl http://localhost:9889/health
curl http://localhost:9889/sessions
curl http://localhost:9889/agents/providers
```

HTTP 错误使用标准状态码，通常返回一个 JSON 的 `detail` 字段。
鉴权与网络行为取决于服务端配置；参见[配置](configuration.md)和[安全](../../SECURITY.md)。

被处理的响应带有一个 `X-Server-Time` 头：服务端的墙上时钟，以带时区偏移的
ISO-8601 时间戳表示（在中间件栈之外抛出的未处理异常 500 则没有）。一个根据服务端
时间戳渲染相对时间的浏览器客户端，可以一次性测出并校正自己的时钟偏差
（曾观察到 WSL2 主机与紧邻它的 Windows 浏览器相差数小时）。该头被列在
`Access-Control-Expose-Headers` 中，因此位于另一个允许来源的页面
（Vite 开发服务器、配置了 `MUSELOOP_CORS_ORIGINS` 的部署）也能读到它；
没有这一条，浏览器会向 `fetch` 隐藏不在安全列表中的头。它只是信息性的；
忽略它的客户端不受影响。

## HTTP 路由族系

### 健康检查与鉴权发现

- `GET /health` 上报服务健康状态。它的 `features` 列表给出对等节点可以依赖的能力；
  `delegation_ceiling` 表示该节点按调用方的委派上限来限制所创建的 terminal，
  并遵守 `caller_ceiling`（见
  [工具限制](tool-restrictions.md#跨-provider-继承)）。
  它的 `instance_label` 是操作者给这台服务器起的名字
  （`MUSELOOP_INSTANCE_LABEL`，未设置时为 null），Web UI 会在页眉中显示它。
- `GET /.well-known/oauth-protected-resource` 在适用时发布 OAuth 受保护资源元数据。

### 事件与 AG-UI

- `/events` 和 `/events/history` 暴露服务端事件。
- `GET`/`POST /agui/v1/stream` 把这台服务器能看到的会话与 terminal 作为一次 AG-UI 1.0 运行提供，
  而 `/agui/v1/emit_ui` 接收生成式 UI 输入。`POST /agui/v1/run` 是审批中断的运行平面，
  `GET /agui/v1/capabilities` 返回它的 AG-UI 1.0 `AgentCapabilities`。

启用方式、事件形态和隐私边界见 [AG-UI](agui.md)。

### Profile、provider 与设置

- `POST /ephemeral-agents` 创建并保存一个需要主动开启的[临时 agent](ephemeral-agents.md)。
- `POST /ephemeral-agents/{name}/claim?caller_id=<creator-terminal-id>` 在一个租约下认领它，
  重新检查策略并敲定 profile。它的请求体接受可选的 `idempotency_key`、
  `claim_id` 和 `model`；按调用指定的模型会被拒绝。它返回认领信息、provider 和已保存的工具，
  以及 `provider_auto`（规格里是否声明了 `provider: "auto"`），或者返回带 `replayed: true`
  的匹配已启动 terminal。
- `POST /sessions/{session}/terminals` 用 `agent_profile`、`caller_id`、`provider`
  和可选的 `claim_id` 查询参数启动它。认领号是 32 个小写十六进制字符。
  `POST /sessions` 没有调用方或认领参数，对已创建但仍待认领的临时名字返回 `not_owner`。
  已回收的名字得到 `ephemeral_expired`（409）；从未创建过的名字得到
  `unknown_ephemeral`（404），`POST /sessions` 也一样。
- `POST /terminals/run-step` 为新建的 terminal 接受 `claim_id`；把它和
  `reuse_terminal_id` 组合会得到 422。策略拒绝使用 `{kind: "ephemeral_policy", rule, message}`。
  `assign` 和 `handoff` 从创建者 terminal 启动归属创建者的临时名字。
- `GET /agents/profiles` 和 `GET /agents/profiles/{name}` 列出并查看
  已安装的 profile。profile 的 `params` 声明会出现在详情
  请求体里：每一项总是带 `type` 和 `required`，只有设置了时才带 `default`、
  `description` 和 `enum`，顺序按声明顺序。见
  [工作流步骤参数](agent-profile.md#workflow-步骤参数)。
- `GET /agents/profiles/search` 用与 `museloop profile find` 相同的服务，
  按能力对已安装、可加载的 profile 排序。
- `GET /agents/profiles/templates` 列出公开模板的元数据（只有 `name` 和
  `description`）；内部的模板文件路径绝不返回。
- `GET /agents/profiles/templates/{category}/{name}/schema` 返回某个模板的
  JSON-Schema。
- `POST /agents/profiles/templates/validate` 按某个模板的 JSON-Schema 校验一个配置对象，
  不写入 profile。
- `POST /agents/profiles/templates/preview` 校验并把模板渲染成
  Markdown，不写入 profile。
- `POST /agents/profiles/validate` 按 profile JSON-Schema 加上 museloop 约定，
  校验一个已完成 profile 的 frontmatter，不写入任何东西。它是 `museloop profile validate` 的
  HTTP 等价物，与 `templates/validate` 不同——后者校验的是模板*配置*对该模板自身 schema 的符合度。
  发现项带严重度标记（`error` 或
  `warning`）；只有错误会清除 `valid` 标志，所以警告只是建议性的。
  响应还携带 `params`，即模型视角下的 profile `params` 块，
  这样编辑器无需解析 YAML 就能展示这些声明。每条声明的形态与
  `GET /agents/profiles/{name}` 返回的一致，
  按声明顺序排列。文本按原样读取，所以 `${VAR}`
  占位符会原样返回 `${VAR}`。空块是 `{}`。当 frontmatter 没有 `params` 键时、
  当某个发现项是 `params` 或其下方的错误时、当一个错误让检查在完成该块之前就停下时
  （比如文档超过了下面的上限）、或当该块作为 JSON 超过 64 KB 时，`params` 为
  `null`。这个上限是为了阻止 YAML 别名把响应撑得远大于请求。该块由
  已校验的声明构建，绝不由解析后的 YAML 构建。
- `GET /agents/profiles/schema` 返回 agent profile 的 JSON-Schema，
  这样客户端就能基于服务端的定义渲染新建和编辑表单，
  而不必重复维护字段清单。
- `POST /agents/profiles/install` 安装一个 profile。`source` 是一个裸的
  profile 名或一个 https:// URL。可选的 `content` 字段（最多 262,144 个字符）
  承载一份由客户端自行读取的 profile 文档，等价于 `museloop install ./agent.md`：
  此时 `source` 必须是一个裸名字，即该文件的主干名，服务端会保存并安装提交的文本。
  服务端绝不会读取请求中指名的路径。Web UI 的 Profiles 标签页用它实现
  **Install → From file…**，可安装一个或多个选定的 `.md`
  文件。需要 `museloop:write` 或 `museloop:admin`。
- `POST /agents/profiles` 在本地存储中根据提供的文档创建一个 profile。
  它与 `install` 刻意区分：后者接受裸 profile 名、https:// URL，
  或客户端读好的文件，而不是一份撰写的文档。该
  请求携带 `name`
  和 `content`；profile 的两个身份——它的存储键和它的
  frontmatter `name`——必须一致，因此不一致是 400，而不是悄悄改名。
  名字冲突返回 409。需要 `museloop:write` 或 `museloop:admin`。
- `PUT /agents/profiles/{name}` 替换一个已有的本地存储 profile，
  且绝不会新建。请求中指定内置或 provider 管理的 profile 会返回 404，
  而不是写入一个会遮蔽原件的本地文件。
  需要 `museloop:write` 或 `museloop:admin`。
- `DELETE /agents/profiles/{name}` 从本地存储中移除一个 profile。
  需要 `museloop:write` 或 `museloop:admin`，与新建和替换相同的守卫，
  这样一套凭证就覆盖整个新建/编辑/删除周期。Scope 是一个扁平集合而不是层级，
  所以在这里要求 admin 会把一个恰好只持有 `museloop:write` 的调用方挡成 403。
  内置 profile 不可删除，理由与它们不可被替换相同。
- 两条写路由都会在持久化任何东西之前，对提交的原文运行 profile 校验器，
  因此无效的 profile 永远到不了磁盘。错误会以 400 拒绝请求并附上发现项；
  警告不阻塞写入，并会在响应中返回，好让客户端在保存成功后把它们呈现出来。
- 校验器拒绝非字符串的映射键。profile 以 YAML 写入，
  而 YAML 允许任意标量作为键，但这个格式由 JSON Schema 描述，
  在其中对象键是字符串。没有这条规则，`mcpServers: {1: {...}}`
  会校验通过并被持久化，然后在加载时失败，因为模型要求字符串键。
  注意 YAML 还会自动把未加引号的日期定型，所以 `2026-01-01:` 是一个
  日期键而不是字符串；这类键要加引号。
- 如果一份文档不能安全地交给后续步骤，它会被提前拒绝，
  依据三条理由之一：渲染出来有多大、嵌套有多深、或者是否包含环。
  原因在于 YAML 锚点把文档的渲染尺寸与字节数解耦了，
  而 schema 步骤会把违规值的一种渲染结果插进它构造的每一条错误消息里。
  链式锚点会成倍放大结构，给一个大标量起别名会成倍放大内容，
  所以一个低于 256 KB `content` 上限的请求无论走哪条路都可能渲染出几个 GB。
  因此上限是按*渲染字节*计的，也就是成本实际付出的单位：最多 1 MB，
  约为能到达的最大请求的 3.8 倍、随仓库附带的最大 profile 的 485 字节的约 2060 倍；
  嵌套最多 64 层（约 21 倍）。超出其中任何一个本身就是一个错误，
  后续步骤都不再执行，因为这类文档的昂贵之处正是那些后续步骤。
  环是被拒绝而不是被度量的：它没有有限的渲染，
  而消费 profile 的 provider 无法序列化它，所以接受它就会持久化一份运行时无法安装的文档。
  单条 schema 发现项在进入响应之前也会被限长，
  这限制了「多个字段各自渲染出一棵子树」的情形。
- 在这些边界之内，已经访问过的容器会被跳过，因此每个违规的
  映射键只会被报告一次，在第一次到达它的路径上。注意这与
  schema 步骤不同，后者不做记忆化，所以一个共享的无效值会在每条引用路径上各报一次。
- 一个 `mcpServers` 条目必须定义 `command`（用于 museloop 启动的 server）
  或 `url`（用于远程 server，其 `type` 指明传输方式）。schema
  之前无条件要求 `command`，这会让写路由拒绝运行时其实接受、
  并原样透传给 provider 的基于 url 的 server。
  两者都不定义的条目仍会被拒绝。`url` 是 `resolve_mcp_server_config` 文档中规定的写法；
  用其他任何键名指明端点的条目两个分支都不满足，会被拒绝。
- profile 写入与 source 路由抛出的每一个 400 都用同一种 `detail` 结构，
  `{"message", "errors"}`，这样客户端永远不必对 `detail` 的类型做分支。
  对于无法归因到某个字段的失败，`errors` 为空，
  但这个键总是存在。它覆盖被拒绝的名字以及 schema 发现项。
  404 和 409 保持 FastAPI 惯用的裸字符串 `detail`，因为
  状态码本身已经能区分，而且没有发现项可附。
- `GET /agents/profiles/{name}/source` 原样返回某个 profile 存储中的文档。
  当文档将被编辑并写回时，请用这个而不是 `GET /agents/profiles/{name}`：
  后者返回的是*解析后*的
  profile，它在解析前已经对原文套用了来自受管环境文件的 `${VAR}` 替换。
  把解析后的文档再走一遍写入流程，会把替换后的值固化进一个明文 profile。
  需要 `museloop:read`、`museloop:write` 或 `museloop:admin`，与 profile
  读取路由现在所带的守卫相同。这里的门禁重要程度不低于解析路由，
  因为这一个会从每个已配置的存储中原样返回存储的字节，
  包括那些解析失败的文档。
- 模板校验与预览要求所选模板包含一个
  `schema.json` 文件。
- `/agents/providers` 上报 provider 可用性。
- 对 `settings.json` 的每一次写入（`POST /settings/*`、会话标签
  端点）都是加锁的读-改-写并原子发布，而且拒绝在一个存在
  但无法读取或解析的 `settings.json` 上运行：响应是一个
  `500`，其 `detail` 会指明问题（绝不会透露服务器路径），
  并且该文件保持原样，不会被正在写入的那一节替换掉。
- `/settings/*` 暴露受支持的 agent 目录、skill 目录和记忆设置。

参见 [Agent Profile](agent-profile.md)和
[配置](configuration.md)。

- `GET /fs/dirs?path=` 列出一个服务端文件夹的子目录
  （只有目录名，绝不返回文件或内容；隐藏文件夹排在可见文件夹之后），
  供文件夹选择器使用，默认是服务器用户的家目录。
  它接受与 `working_directory` 相同的操作者手写写法（见「会话与 terminal」），
  但绝不创建任何东西，并且像 `GET /settings/agent-dirs` 一样受读 scope 门禁。
  注意它披露了什么：服务器用户能读的任何路径下的子目录名，
  只受路径策略封禁的子树限制（`/etc`、`/proc`、`/sys`、
  `/dev`、`/root`、系统二进制与库目录树在任何深度都被拒绝，`/dev/shm` 除外；
  `/` 和 `/tmp` 本身仍可列出，好让选择器能向下进入）。
  这仍然强于 `working_directory` 已经给调用方的存在性检查，
  所以在启用鉴权的部署下，一个只读 scope 的令牌可以枚举允许的目录树；
  如果你的部署形态需要，就把它限制在一个根目录下。

### 技能

- `/skills/{name}` 获取一个已安装的 skill。

发现、安装与目录行为见 [Skills](skills.md)。

### 会话与 terminal

- `/sessions*` 创建、列出、查看和删除会话。
- `/sessions/{session_name}/terminals*` 创建并列出会话内的 terminal。列出的每一行还带 `status`，
  即监控器最后套用的状态（从未观测到时为 `null`）。与 `GET /terminals/{id}` 不同，
  它不会重新探测，所以一个没有任何人轮询的 terminal 可能在空闲之后仍显示 `processing`，
  直到它的状态被下次轮询刷新。
  列表按最旧在前排序，索引 0 是该会话的主控——
  `museloop session status`/`list` 依赖这一点。如果需要别的顺序，
  请在客户端按 `last_active` 排序。
- `/terminals/{terminal_id}*` 查看 terminal、发送输入或按键、读取
  输出和工作目录状态、退出 provider，以及删除 terminal。
- terminal 响应带有 `identity_verified`，表示 `kiro_cli` terminal 的
  身份检查是否已通过：通过之前是 `false`（在此期间 museloop 会拒绝向它输入，
  不管 `status` 说什么），通过之后是 `true`，对其他 provider 以及
  比该记录更老的 Kiro terminal 是 `null`。见
  [Kiro CLI](kiro-cli.md)。
- terminal 响应带有 `delegate_tools`，即该 terminal 记录的委派
  上限。`POST /sessions/{session_name}/terminals` 要求 `caller_id`（没有则 403），
  并会把请求的 `allowed_tools`（客户端字符串或 profile
  解析结果）与该调用方记录的上限对照，超出则返回 `403`；
  消息会点名父方、子方、超出的工具和补救办法。一位**操作者**往已有会话里
  添加 terminal（Web UI 的 Add Agent 按钮）用的是 `POST /sessions/{session_name}/terminals:operator`：
  查询参数相同，只是少了 `caller_id`/`defer_init`，请求体可选 `{"description": ...}`，
  而新 terminal 会像 `POST /sessions` 那样记录 profile 声明的上限。
  它是一个独立的子路径，所以任何现有请求都不会误落到它上面，
  而且当请求同时指定了调用方（`caller_id`、`caller_ceiling`、
  `delegating_terminal_id`，或请求体里带
  `MUSELOOP_CALLBACK_TERMINAL_ID` 的 `env_vars`）时，它返回 `400`。`POST /sessions?memory_manager=true` 会在响应中
  以 `memory_manager` 字段报告 sidecar 的结果
  （`{"state": "scheduled" | "refused", "detail"}`）；若主方的上限不覆盖 sidecar 所需的
  `@museloop-mcp-server, fs_read, fs_list`，则得到 `refused` 且不生成 sidecar。
  创建响应可能携带 `launch_notes`，一个给操作者看的字符串列表；
  目前只有当操作者的 `kiro.v3_allow_unverified_versions` 开启项
  接受了一个仍在等待校验的 kiro-cli 版本时的 Kiro v3 启动才会有它
  （暂定，#1167）。它从不被持久化，其他情况下为 `null`。`POST /sessions` 和 `POST /terminals/run-step` 在
  JSON 请求体里接受 `caller_ceiling`，用于位于另一个节点上的调用方（远程
  `assign`/`handoff`）；它与本地 `caller_id` 同时出现会被拒绝；当请求体的 `env_vars` 带有
  `MUSELOOP_CALLBACK_TERMINAL_ID` 时它是必需的（远程 assign 的形态），
  而当那个回调 terminal 有本地行时，所声明的上限必须落在该行之内。
  `caller_id` 和 `caller_ceiling` 在共享 bearer 下仍然是客户端声明
  （按 terminal 的凭证在 [#965](https://github.com/musey168/museloop/issues/965) 中跟踪）；
  这保证了什么、没保证什么，见
  [工具限制](tool-restrictions.md#跨-provider-继承)。
- `POST /sessions`、`POST /sessions/{session_name}/terminals` 和
  `POST /sessions/{session_name}/terminals:operator` 接受可选的 `engine` 查询
  参数，而 `POST /terminals/run-step` 接受可选的 `engine` 请求体字段：Kiro
  引擎，`v2` 或 `v3`（`kas` 是 `v3` 的别名）。它只在 `kiro_cli` provider 下有效，
  并且如果 profile 设置了 `engine`，必须与之一致。省略时用 profile 的 engine，
  再否则用 `v2`。临时 Kiro helper 只在 v3 上运行：显式的 `v2` 会被拒绝，
  报 `kiro_ephemeral_engine:v2`；请省略 engine 或使用 `v3`（`kas`）。见 [Kiro v3（预览）](kiro-cli.md#kiro-v3预览)。
- `GET /terminals/{terminal_id}/output?mode=full` 返回 StatusMonitor 的
  滚动缓冲区（流式输出中最近的 `state_buffer_max` 字节——
  服务端设置，默认 32KB，见[配置](configuration.md)），
  而不是无限制的回滚内容。超长会话会被截断成尾部；要看完整历史请用
  磁盘上的 terminal 日志。
- terminal 创建接受 `use_worktree`（布尔值，默认 `false`，issue #100
  阶段 1）：它在独立分支上准备一个隔离的 `git worktree`，而不是
  按给定值共享 `working_directory`，要求解析后的目录位于某个 git 仓库内。
  删除时，worktree 的工作树内容总会被丢弃，但分支只在没有未合并
  提交时才会被删除——如果需要保留，请在 terminal 被删除之前完成提交和合并/推送。
  完整行为见 MCP 的 `handoff`/`assign` 工具说明。
- `POST /sessions`、`POST /sessions/{session_name}/terminals` 和
  `POST /sessions/{session_name}/terminals:operator` 上的 `working_directory`，
  会按操作者在浏览器输入框里手写的方式在边界上规范化：剥掉外围
  引号（资源管理器的"复制为路径"）、展开 `~`，并且在 WSL 上
  把 Windows 盘符路径（`C:\x\y` 或 `C:/x/y`）翻译成交互挂载点
  （`/mnt/c/x/y`），前提是该盘已挂载。规范化本身不触碰任何磁盘内容。
  结果会对照与 MCP 工具相同的路径策略检查（目标不存在时按最近的
  存在祖先判断，因此 `/tmp/new` 和 `/etc/new` 会被拒绝）。相对
  路径、已存在的非目录、未挂载的盘符、走出自己盘符的 Windows 路径、
  超过 255 字节上限的文件夹名，或操作系统拒绝创建的
  目录，都是一个带白话 `detail` 的 `400`，而不是来自 tmux 的 `500`。见
  [工作目录](working-directory.md)。
- 同样这三条路由上的 `create_working_directory`（默认 `false`）让
  请求选择「创建」一个缺失的 `working_directory`。默认关闭，因此
  该目录必须已存在——这正是 MCP `handoff`/`assign` 工具说明
  所陈述的契约，而它们什么也不发送。看板会在操作者输入了路径时
  发送 `true`。当请求确实选择开启时，目录只会在会话或 terminal 真正
  要被创建时才创建，排在重复会话、会话未找到、terminal 上限和委派上限
  检查之后，所以在任何一处被拒绝的请求都不会留下任何东西。
- `GET /sessions/{session_name}`、`DELETE /sessions/{session_name}` 和
  `POST /sessions/{session_name}/label` 以与 `POST /sessions` 相同的方式
  对名字做前缀规范化，所以 `demo` 和 `museloop-demo` 在每条路由上
  都指向同一个会话。
- `POST /sessions/{session_name}/label` 带上 `{"label": "..."}` 会为一个会话设置
  友好的显示名（会去掉首尾空白；超过 60 个字符是
  `422`，含控制字符或换行是 `400`；空字符串会清除它）。它是一个纯粹
  显示用的别名，存放在 `settings.json` 中，在 `GET /sessions` 和
  `GET /sessions/{session_name}` 上以 `label`（或 `null`）呈现，
  并且在会话被删除时清除；任何引用真实 tmux 会话名的东西都不受影响。
  为一个不存在的会话设置标签是 `404`；清除则无论如何都被接受，
  因为在 museloop 之外被干掉的会话会留下标签，而这是移除它的唯一途径。
  在一个存在但无法读取的 `settings.json` 上设置或清除会得到 `500`，
  磁盘上不会有任何变化；删除会话时会记录同样的状况并正常完成。
- `POST /sessions` 在创建时接受可选的 `group`/`metadata`，让会话的
  初始 terminal 加入同级发现（会话中途的 worker 则改用
  `PATCH /terminals/{terminal_id}/group`/`metadata`——见下文）。
  `group` 是一个从通用到具体的有序数组（例如
  `["tenant_1", "project_5"]`）；`metadata` 是一个自由格式的 JSON 对象，
  运行中的 agent 通过 `update_metadata` MCP 工具更新它。两个 PATCH
  端点都是整值替换而不是合并，在并发调用下后写者胜，
  并且对省略的字段返回 `422`（显式的 `null`/`[]`/`{}` 会清空该值；省略它则不会）。
- `GET /terminals/{terminal_id}/siblings` 列出与 `terminal_id` 自身 `group`
  共享前缀的其他 terminal，可选地按 `depth` 收窄；
  调用方永远看不到比它自己 group 更宽的范围，而没有设置 `group` 的
  terminal 找不到任何同级。默认按会话限定——
  除非显式传入 `cross_session=true` 开启，否则结果还会被过滤到调用方自己的
  tmux 会话。同级的 `metadata` 是 agent 自撰的、不可信的内容——
  与入站 `send_message` 正文属于同一个信任域。
  `list_siblings`/`update_metadata` MCP 工具还要求 `allowedTools` 中有
  `discovery` 条目——这是与编排工具分开的一次单独开启，
  没有捆绑进 `@museloop-mcp-server`——见
  [工具限制](tool-restrictions.md)和
  [发现工具共存](discovery-tool-coexistence.md)。

**`group` 是组织性标签，不是安全边界。** 在默认安装且关闭鉴权的情况下，
worker 本来就已经拥有对这个 API 的本地 shell 访问权，
所以 `group`/`discovery`/会话限定即使一起使用，也不提供租户
隔离或访问控制保证——不要在它们之上构建安全边界。

这些路由中用到的 terminal 标识符是八字符十六进制字符串。
面向操作者的选择见[控制平面](control-planes.md)。

#### Terminal 描述

terminal 响应包含一个持久化的 `description: string | null`，与
`metadata` 和 `group` 相互独立。可选的 JSON `description` 字段被
`POST /sessions`、`POST /sessions/{session_name}/terminals` 和
`POST /terminals/run-step` 接受。创建时会替换行分隔符（包括 CRLF、
NEL 和 Unicode 行/段分隔符）为空格、移除剩余的 C0/C1
控制字符（`U+0000–001F`、`U+007F–009F`，含中间的行内制表符）、
去掉首尾空白，并截断到 64 个 Unicode 码点。这既不计字节，也不计
可见的字形簇。规范化后的空值存为 `null`。

对于 `POST /sessions` 的第一个 terminal，省略 `description` 会用
所给的会话名作为其默认描述。显式的 `{"description": null}`
会抑制这个默认值。生成随机会话名的客户端应发送 `null`；其他创建路由没有会话名默认值。

`PATCH /terminals/{terminal_id}/description` 替换该值并返回
更新后的 terminal。启用鉴权时它需要 `museloop:write` 或 `museloop:admin`。
它的 JSON 请求体必须包含 `description`：省略该键返回 `422`，
而 `null`、空字符串或纯空白会清空该值。
编辑会套用同样的规范化，但**拒绝**超过 64 个码点的规范化值，
返回 `422` 而不是截断它。对一个不存在的 terminal 提交有效请求体会返回 `404`；
无效请求体可能在检查存在性之前就返回 `422`。

复用 terminal 不会更新它的描述。幂等的创建重试
也会保留操作者随后的编辑。一个非空的规范化创建
描述参与请求指纹：省略它与在重试时提供一个非空描述并不等价。
规范化适用于新的输入和编辑；已有的行和已存储的指纹不做迁移。

#### 委派请求体字段

三个 JSON 请求体在决策点上携带委派决策字段
（见[启动决策](decisions.md#决策点与状态)）：`CreateTerminalBody`
（`POST /sessions/{session_name}/terminals`）、`CreateSessionBody`（`POST /sessions`），
以及 `RunStepRequest`（`POST /terminals/run-step`）。

- `delegation_message: string | null`（默认 `null`）三个请求体都接受。
  如果提供，空字符串返回 `422`；否则它必须是一个非空字符串，或者干脆不提供。
  在 `CreateTerminalBody`/`CreateSessionBody` 上它是委派决策唯一读取的来源——
  只有它存在时决策才会运行。在 `RunStepRequest` 上，提供时它会替代 `prompt`
  成为决策的输入，不提供时则回落到 `prompt`。
- `delegation_kind: "handoff" | null`（默认 `null`）只有
  `CreateTerminalBody` 和 `CreateSessionBody` 接受。只接受字面量 `"handoff"`；
  其他任何值返回 `422`。设置它要求
  `delegation_message` 也被设置且 `initial_message` 不存在，否则
  请求返回 `422`（"delegation_kind requires delegation_message and no
  initial_message"）。只设置 `delegation_message` 而不设置 `delegation_kind`，
  则要求 `initial_message` 被设置且
  `initial_message_orchestration_type` 等于 `"assign"`，否则请求
  返回 `422`（"delegation_message requires delegation_kind or an ASSIGN
  initial_message"）。
- `orchestration_type: "handoff" | null`（默认 `null`）是 `RunStepRequest`
  中与 `delegation_kind` 对应的字段——这个请求体没有 `delegation_kind` 字段。
  `orchestration_type` 和 `delegation_message` 必须一起提供或
  一起省略，否则请求返回 `422`（"orchestration_type and
  delegation_message must travel together"）。这项检查先跑，
  所以只提供其中一个字段又同时带 `reuse_terminal_id` 时，
  返回的是「必须一起走」那个 `422`，而不是下面那个。两个字段一起
  与 `reuse_terminal_id` 组合则返回 `422`（"delegation fields cannot be combined
  with reuse_terminal_id"）。

### 持久的 handoff 结果

- `POST /terminals/run-step` 运行一个 agent 步骤，并接受可选的
  `job_id`（32 字符小写十六进制，例如 `uuid4().hex`，由调用方生成）。
  提供它就等于选择持久化；省略它则行为与之前完全一致，没有持久化开销。
- 步骤级的 `detail.kind` 区分 worker 失败（`error` → 502）、
  带内 provider 拒绝（`provider_error` → 502）和超时（`timeout` →
  504）；调用方按 `kind` 分支，而不是只看数字状态码。被复用的 Kiro
  terminal（`reuse_terminal_id`）若其身份检查仍在进行，会返回
  `identity_pending` → 409 并带 `retryable: true`：什么也没有被键入，
  所以等就绪后重试同一次调用即可。
- `GET /handoff-results/{job_id}` 取回该 `job_id` 的持久化记录。
  `state` 是 `running`（步骤仍在进行）、`completed`
  （结果在 `last_message` 中）或 `error`（失败信息在 `error_message` 中）。`404`
  意味着这个 `job_id` 未知——从未发出，或已被保留期清理
  （`RETENTION_DAYS`，与 terminal 和收件箱消息同一窗口）
  清掉。
- 当 `handoff` 返回 `pending=true` 并带 `job_id` 时使用它：MCP
  传输层在结果到达之前关闭了，但该步骤的结果在 worker terminal 被拆除之前
  已经写在服务端了。agent 会调用 `get_handoff_result` MCP 工具，
  而不是直接调这条路由。
- 和其他提供内容的 GET 一样受 scope 门禁（`read`、`write` 或 `admin`）：
  `last_message` 承载原始 worker 输出。只在配置了 IdP 时才强制执行；
  在默认安装且关闭鉴权时它是空操作。把 `job_id`
  当作一项能力来对待——它是取回那份输出的唯一凭证。

### 收件箱

- `/terminals/{terminal_id}/inbox/messages` 发送并读取 terminal 的收件箱消息。

agent 通常使用会话内的
[主管协议](../../skills/museloop-supervisor-protocols/SKILL.md)，
而不是直接调用这些路由。

### 工作流

- `/workflows*` 创建、更新、删除、校验和查看工作流规格。
- `POST /workflows` 创建一个规格（`201`）；需要 `museloop:write` 或 `museloop:admin`。请求体是
  `{name, source, tier}`。`tier` 是 `"python"`（默认）或 `"yaml"`，服务端据此
  选择文件扩展名：`<name>.py` 或 `<name>.yaml`。名字必须是裸的，不带
  路径也不带扩展名。无效规格或被拒绝的路径返回 `400`，已存在的名字或 tier
  冲突返回 `409`，存储失败返回 `500`。
  - 创建 YAML 时，会先用 YAML 语法检查校验源码再写入。它返回
    `{name, path, content_hash, findings, status, reserved_notes}`，其中 `findings` 为空，
    `status` 是 `pass` 或 `pass_reserved`，`content_hash` 是所写字节的 sha256。
  - 创建 YAML 时，若 YAML 解析不了或语法检查失败（detail 会列出每个错误）、
  若规格的 `name:` 与路由名不一致、或源码超过 256 KiB，则返回 `400`。
    若两个 tier 中任一 tier 下已存在同名工作流（以 `<name>.yaml`、`<name>.yml` 或 `<name>.py` 存在），
    则返回 `409`。
- `PUT /workflows/{name}` 替换一个规格（`200`），需要必填的 `expected_hash`；
  需要 `museloop:write` 或 `museloop:admin`。它接受同样可选的 `tier`，默认为
  `"python"`。未知名字返回 `404`，哈希过期或 tier 冲突返回 `409`，无效规格
  或被拒绝的路径返回 `400`，存储失败返回 `500`。
  - 更新 YAML 时会替换其自身路径（`<name>.yaml` 或 `<name>.yml`）上的 YAML 文件，
    并返回与创建 YAML 时相同的响应体。当该工作流是 Python
    工作流时它也会返回 `409`，当 `<name>.yaml` 和 `<name>.yml` 同时存在时也一样。
- `GET /workflows/{name}` 返回解析后的规格。对 YAML 规格，请求体还带有 `path`、
  `source`（文件文本）和 `content_hash`（文件字节的 sha256）。这个哈希就是
  YAML `PUT` 所比较的 `expected_hash`。每个 YAML 步骤带有 `call` 和 `params`，
  当文件没有设置它们时它们为 `null`。YAML 请求体还带有 `format_version`，
  即文件所写的格式，以及 `needs_upgrade`。对格式 1 的文件，
  解析出的规格是它的升级后形态，所以读起来像格式 2。Python 规格的请求体不变。
- `DELETE /workflows/{name}` 删除一个规格及其索引行（`200`）；需要 `museloop:admin`。
  未知或已删除的名字返回 `404`；无效路径返回 `400`。
- `GET /workflows/{name}/upgrade` 预览一个 YAML 工作流升级到当前规格
  格式的结果（`200`）；需要 `museloop:read`、`museloop:write` 或 `museloop:admin`。请求体带有
  `from_version`、`to_version`、`needs_upgrade`、原文 `source` 和升级后的 `upgraded_source`、
  升级会丢弃的 `removed_keys`（格式 1 忽略的键、步骤的 `when` 都在其中）、
  文件是否 `has_comments`（注释不会被保留），以及 `POST` 所比较的
  `content_hash`。同名的 `.py` 文件返回 `409`。
- `POST /workflows/{name}/upgrade` 写入该升级（`200`），请求体是 `{expected_hash}`；
  需要 `museloop:write` 或 `museloop:admin`。它会基于磁盘上的文件重新计算升级，
  因此预览之后被改动的文件会以 `409` 被拒绝。它写入预览时读到的那个文件，
  所以即使该文件名与工作流的 `name:` 不同也会保留其名字。
  - 任一升级路由返回的 `409` 都带 `detail: {message, kind}`。`kind` 是
    `stale_hash` 表示文件在预览之后被改动，重新读一次升级即可修复。
    它是 `tier_collision` 表示有同名的 `.py` 文件，是 `write_conflict` 表示
    该文件不直接位于 workflows 文件夹里。重新读一次升级两者都修不好。
  - 从更旧文件启动的运行会带着升级提示被 `409` 拒绝；恢复则不会被拒绝。
- `POST /workflows/validate` 恰好接受 `path` 或 `source` 之一（`200`）；
  需要 `museloop:read`、`museloop:write` 或 `museloop:admin`。`source` 形式校验一份草稿
  而不写文件。它可选的 `tier` 决定检查方式：`"python"`（默认）把
  源码当脚本做 lint，而 `"yaml"` 返回 YAML 结果
  `{status, reserved_notes, errors, format_version, removed_keys}`。`status` 是 `pass`、
  `pass_reserved`、`fail` 或 `upgrade_required`。`upgrade_required` 表示一个格式 1 的文件
  其升级后形态通过了校验；`removed_keys` 列出它的升级会丢弃什么，而
  `format_version` 是文件所写的格式。校验或大小失败会在 `200` 的结果中
  报告。同时提供两种形式或都不提供、在带 `path` 时又发送 `tier`、
  或发送无法编码为 UTF-8 的源码，都返回 `400`。
  - 对 YAML 规格，无论哪种形式，语法检查通过后，每个步骤的参数
    都会对照其 profile 声明的参数做检查。每条错误都会加入 `errors` 并让
    `status` 变成 `fail`。未安装或加载失败的 profile 不添加错误。见
    [Profile 声明的参数](workflows.md#profile-声明的参数)。

当启用鉴权时，规格路由的 scope 检查生效。

- `POST /workflows/runs` **内联**启动一次运行并保持连接直到它
  结束，返回完整结果。它可选的 `working_directory` 字段用于选择
  脚本运行的项目根目录；对 YAML 工作流则忽略该字段。`caller_id`（在 `:submit`、`resume` 和步骤重放上也有）
  指明启动这次运行的 terminal；此后每个 agent
  步骤都受该 terminal 记录的委派上限约束。它会被持久化在
  运行日志行上，因此恢复时会重新绑定到原始调用方。一个脚本层级的
  `POST /terminals/run-step`，若其运行没有存活记录（服务端重启过），会被
  拒绝并返回 403。
- `POST /workflows/runs:submit` **异步**启动一次运行：一旦运行被持久化记入日志，
  它就返回 `202` 和 `{run_id, state, links}`，然后在后台驱动这次运行。
  `links` 映射总是带 `self`/`status`/`result`/`cancel`；
  `events` 只在提供 events 路由的构建中出现，所以要把它当作可选项。
- 两条运行路由都会以 `501` 拒绝使用保留模式的 YAML 工作流、
  `call` 为 `assign` 或 `send_message` 的步骤，
  或设置了循环字段（`until`、`max_iterations`、
  `on_stall`、`on_no_progress`）的步骤。拒绝发生在运行被记入日志之前，
  所以不存在对应的运行行。步骤的 `when` 不算保留：见
  [YAML 步骤字段：`when`](workflows.md#yaml-步骤字段when)。
- 两条运行路由都会以 `422` 拒绝步骤参数不符合其 profile 声明的
  YAML 工作流。`detail` 是一个字符串，用 `; ` 连接每一条错误。
  拒绝发生在运行被记入日志之前。恢复和步骤重放使用已记入日志的规格，
  不再检查。
- `GET /workflows/runs` 按最新在前列出已记入日志的运行（`?state=`、`?limit=`）。
- `GET /workflows/runs/{run_id}` **查看**一次运行：运行元数据、当前状态，以及
  每个步骤的持久化投影——包括步骤完整的 `output_json` 和
  `error` 文本。⚠️ 这是整个接口上载荷最大的读操作，而且它返回的
  输出**不受** `workflow_journal_capture_output` 门禁；见
  [配置](configuration.md#记忆memory) 里的保留说明。它是
  更早的状态快照形态的超集，所以只读
  `state`/`current_step_id`/`steps[].{id,state,attempts}` 的调用方不受影响。
  - `steps[].terminal_id` 在步骤的 terminal 一存在时就被设置，包括步骤
    还在运行的时候。在运行视图之前，它只在步骤结束后才被设置，而且对 YAML
    运行从不设置。
  - `steps[].result` 是步骤的最终答案，或 `null`：
    `{"text": "...", "status": "completed", "truncated": false, "redacted": false}`。
    它从步骤保存的结果信封中解析而来。`text` 是步骤最后一条 terminal
    消息，密钥已被脱敏（`redacted`）并限长在 32 KiB（`truncated`）。失败
    或被取消的步骤其 `text` 为空，并以 `status` 呈现其状态。`result` 为
    `null` 的情形有：步骤尚未落定、运行早于运行视图，以及信封无法解析。
- `GET /workflows/runs/{run_id}/steps/{step_id}/screen` 返回一个运行中步骤的画面：
  `{terminal_id, text, truncated, redacted, captured_at}`。`text` 是无
  转义码的纯文本：可见画面加上它上方的回滚内容，最多 200 行和
  64 KiB，密钥已脱敏。terminal 按其宽度折行的行会先被拼接，
  因此被折行的密钥仍会被脱敏。herdr 无法拼接它们，所以在 herdr 上
  跨行拆开的密钥不会被脱敏。`captured_at` 是 ISO-8601 的 UTC 时间。该捕获是
  只读的：它不附加客户端、不发送输入，也绝不调整 agent 的窗口尺寸。
  `run_id` 或 `step_id` 格式错误返回 400；运行或步骤未知、
  或步骤没有记录 terminal 返回 404；已经结束的 terminal 返回 410（请改读转录）。
- `GET /workflows/runs/{run_id}/steps/{step_id}/transcript` 返回一个已完成步骤保存的
  转录：`{terminal_id, text, truncated, redacted}`。`text` 是
  terminal 的 `<terminal_id>.scrollback` 文件的最后 256 KiB，
  从行首开始，密钥已脱敏。
  museloop 保存该文件时会拼接折行的行，理由与画面相同。
  密钥在文本被截断之前脱敏，因此在截断处被拆开的密钥绝不会被部分返回。
  `truncated` 表示文件内容多于 `text`。`run_id`
  或 `step_id` 格式错误返回 400；运行或步骤未知、没有记录 terminal、
  或还没有转录文件（步骤仍在运行、运行早于运行视图、
  或文件在 `RETENTION_DAYS` 之后被删除）返回 404。
- 两条步骤路由都从步骤的日志行取 terminal id，绝不从
  请求中取。
- `GET /workflows/runs/{run_id}/result` 返回完整保留的结果。它由
  日志组装而成，所以它能回答**已脱离、进行中或重启后**
  的运行——不只是已完成的运行。不会返回运行级的 `output` 字段（运行级输出
  不入日志）；逐步输出在 `steps[].output` 上。
- `GET /workflows/runs/{run_id}/artifacts` 列出该运行的字符串输入中那些指向 Web UI
  可以展示的报告文件的项：`{run_id, artifacts: [{input, path, available, size}]}`。
  `GET /workflows/runs/{run_id}/artifacts/{input_name}` 以
  `{run_id, input, path, size, content}` 返回该文件。调用方指定的是一个**输入名**，绝不是路径：
  记录下来的值必须能解析（跟随符号链接）到系统临时目录
  直下一个常规的 `.md` 文件，且至多 256 KiB。运行未知返回 404；未声明或非字符串的
  输入返回 400；该目录之外的路径或非 `.md` 返回 403；没有这样的文件返回 404；太大
  返回 413（被拒绝，绝不截断）。
- `POST /workflows/runs/{run_id}/cancel` 以协作方式取消一次运行；
  `POST /workflows/runs/{run_id}/resume` 重新驱动一个崩溃/失败的运行。当运行的日志规格
  设置了循环字段时，恢复会返回 `501`，这可能发生在该拒绝存在之前就已记入日志的运行上。
- `POST /workflows/runs/{run_id}/steps/{step_id}:replay` 实时重新执行**一个**已记录的步骤，
  其提示词从该运行的日志中解析（规格快照、已解析的输入、
  前序输出）。可选请求体 `{prompt_override}` 替换提示词*模板*
  （其中的 `{{...}}` 引用仍针对该运行解析）。它需要写 scope，因为它会运行
  一个 agent——但对这次运行而言是只读的：不写日志行也不发事件，
  因此一个步骤可以被反复探测、并发探测，甚至在一个仍在进行的运行上探测。
  这也意味着重放对把日志当审计日志来读的读者是不可见的（它们改为以 INFO 级别记录）。
  仅 YAML 层级（脚本层级 → 400）。失败的步骤是一个 `200`，
  其响应体携带 `error`/`error_kind`；运行或步骤未知 → 404，
  规格快照不可用 → 422，提示词无法解析或为空 → 400。这个 `200`
  也覆盖终端层的失败，不只是步骤超时：一个始终无法初始化的 provider
  和一个输出无法提取的已完成步骤，都被当作数据上报，
  因为两者都不说明请求有问题。4xx/422 那一组恰好是预检项——
  其中每一项都在步骤运行之前就已判定。与审批相关的 profile 或记忆
  漂移会在步骤启动前返回 `409` 和 `detail.kind: "plan_inputs_changed"`。
- `GET /workflows/runs/{run_id}/events` 返回该运行的有序事件时间线，并标出
  任何**已声明**的缺口。一条内容协商路径，两个分支：发送
  `Accept: text/event-stream`（或 `?stream=true`）获得实时 SSE 跟随，否则
  返回 JSON 分页。`?after_seq=` 是重放游标，必须 `>= 0`；在 SSE 分支上
  它优先于 `Last-Event-ID`。缺口是服务器在一次追加丢失时声明的数据——
  绝不由客户端根据 seq 编号推断。
  - `terminal.created` 在步骤的 terminal 一存在时就被发出，早于步骤
    结束。每次打开 terminal 的尝试都会发出一条，带 `step_id`、`attempt`、
    `terminal_id`、`provider` 和 `agent_profile`。每次尝试内的顺序是
    `step.attempt.started`、`terminal.created`，然后是该尝试的
    结果（`step.completed`、`step.attempt.failed`、`step.failed` 或 `step.skipped`）。
    结构化输出的重新提示会在同一次尝试内于一个新 terminal 上运行，并发出
    它自己的 `terminal.created`，`attempt` 相同，位置在 `step.reprompted` 之后。
  - `step.skipped` 带一个 `reason`：`upstream_halt`（更早的步骤让运行停止）、
    `cancelled`（运行被取消）、`condition_false`（该步骤的 `when` 不成立）、
    `upstream_skipped`（该步骤的提示词用到了某个被跳过步骤的答案）或
    `not_on_path`（没有任何运行过的步骤把运行导向它）。被自身条件、
    `upstream_skipped` 或 `not_on_path` 跳过的步骤从未启动，因此没有尝试事件。
    被 `upstream_skipped` 跳过的决策步骤仍会决定它的 `next`。校验
    会给这类步骤一个 `else`，而读取被跳过步骤的分支为假。如果某个分支
    读取了一个没有已校验答案的步骤，该步骤还会发出 `step.failed`，
    `error_kind` 为 `condition`。`when` 无法判定的步骤——因为
    它读取的步骤没有已校验答案——发出 `step.failed`，`error_kind`
    为 `condition`，`attempt` 为 0。
- `GET /workflows/runs/{run_id}/compare?against={other_run_id}` 上报两次运行之间的逐步
  差异。输出在引用层面比较，绝不通过对载荷做 diff。
  **任一**一侧的 id 未知都是 404，不是部分比较。
- `GET /workflows/runs/{run_id}/diagnostics` 返回一个排障包：规格
  标识符 + 内容哈希、脱敏后的输入、带已声明缺口的事件时间线、
  步骤结果、provider/agent/engine 环境，以及 terminal/产物引用。
  只有在 `workflow_journal_capture_output` 开启时才会出现输出摘录；
  请求体中的 `capture_enabled` 声明了是哪种姿态生成了这个包。
- `DELETE /workflows/runs/{run_id}` 在一次级联中移除一次运行及其全部保留数据（运行行、
  步骤、事件、seq 高水位）。需要写或 admin scope。
  **正在运行**的运行返回 409——请先取消它；已经不存在的运行返回 204。
- `GET /terminals/{id}/output/range?start=&length=` 读取 terminal 只追加日志的
  一个字节精确窗口，用于把一个步骤与它产生的 terminal 输出对应起来。
  `length` 在服务端有上限。

上面这七个读操作（查看、步骤画面和转录、事件、比较、
诊断，以及运行列表）在**启用鉴权时**需要 `museloop:read`、`museloop:write` 或 `museloop:admin` scope。
在没有配置 IdP 也没有 `MUSELOOP_AUTH_LOCAL_TOKEN` 的情况下
（也就是默认情况），这项检查不起作用。

参见[工作流](workflows.md)。

### 集群

museloop 集群 worker 的只读视图，通过集群的 worker broker 访问
（museloop-server 环境中的 `MUSELOOP_ELASTIC_BROKER_URL` / `MUSELOOP_ELASTIC_BROKER_TOKEN`）。没有
配置 broker、无法访问或出错，都会返回带 broker 消息的 `503`。
释放 worker 和关闭集群仍然是 CLI 动作（`museloop worker release`、
`museloop fleet shutdown`）。这是 `museloop fleet` 背后的 Kubernetes worker 集群，
不是 AG-UI 流里的会话-终端集群。

- `GET /fleet/status` 对应 `museloop fleet status`：`{broker, live, cleanup_pending, states}`。
- `GET /fleet/workers` 对应 `museloop worker list`（`?all=true` 对应 `--all`）：
  `{broker, workers: [{worker_id, state, reason, agent_profile, provider, age_seconds,
  workload_present, cleanup_pending, lease_tracked}]}`。只返回这些字段。
- `GET /fleet/workers/{worker_id}` 对应 `museloop worker status`：
  `{worker_id, lease, terminal, terminal_error, last_output}`。`terminal` 带
  `{id, name, session_name, agent_profile, provider, status}`；`last_output` 限长在
  4000 个字符。id 格式错误是 `400`；既没有租约也没有应答的 worker 是 `404`。

### 记忆与图

- `/settings/memory` 上报记忆启用状态（包括 `learning_enabled`）。
- `/memory*` 列出、读取、导出和删除记忆。
- `/memory/relationships*` 列出、创建、打补丁、固化、拒绝和
  软删除记忆之间的类型化关系。`GET` 需要读 scope，
  并受 `limit` 限制（默认 50，最大 100）；变更类路由需要写 scope。
  `DELETE` 是软删除——该行会保留并标记 `status=deleted`。
- `/graph/{provider}*` 投影并导出图视图。
- `/outcomes` 记录（`POST`，写 scope）并列出（`GET`）自学习闭环的
  工作流结果。当 `memory.learning_enabled` 为 false 时两者都返回 404，
  并且**当 `settings.json` 存在但无法读取时返回 503**——学习采用失败关闭，
  所以一个不可读的文件在内部会被解析为「已禁用」，
  而把它报告成 404 等于对调用方讲了一个关于文件系统故障的配置故事。
  `report_outcome` / `list_outcomes` MCP 工具调用的就是这些路由。
  `POST /outcomes` 还接受可选的 `launch_terminal_id`（即 MCP
  工具的 `terminal_id`），它把该结果关联到那个 terminal 的启动
  记录。写入任何东西之前，这个关联会对照已存储的记录做检查：
  只有自述（`source_terminal_id` 等于
  `launch_terminal_id`）或该启动的直接创建者（记录中的
  `caller_id`）才允许关联。当那个 id 存在记录
  但没有一条绑定到上报方时，或者当 `launch_terminal_id` 没有配套的 `source_terminal_id` 时，
  该路由返回 **403** 且不写入任何东西。
  当发送了 `launch_terminal_id` 时，响应会携带 `launch_linked`：结果被并入一条启动记录时为 `true`，
  没有关联写入时为 `false`（该 id 没有记录、对一个已经结束的启动做了自述，
  或该关联无法读取或写入）。
- `/internal/memory/*` 在不拥有该数据库的节点上提供记忆工具
  （`MUSELOOP_MEMORY_API_URL`）。它的 `key` 先被宽松地校验再被规范化，
  与这些工具一直在进程内所做的处理一致——严格的
  操作者规则会拒绝那些没有网关也能正常工作的键。

参见[记忆](memory.md)、[自学习](self-learning.md)和
[知识图谱查看](knowledge-graph-viewing.md)。

### 流程

- `/flows*` 创建、校验、列出、读取、编辑、删除、启用、停用和运行
  定时流程。`GET` 路由需要 `museloop:read`、`museloop:write` 或 `museloop:admin`；修改流程的
  路由需要 `museloop:write` 或 `museloop:admin`；`DELETE /flows/{name}` 需要
  `museloop:admin`。
- `POST /flows/validate` 检查一份流程定义，不写入任何东西（`200`）；需要
  `museloop:read`、`museloop:write` 或 `museloop:admin`。请求体是 `{name, schedule, agent_profile,
  provider, prompt_template}`，其中 `provider` 默认为 `kiro_cli`。某些
  `POST /flows` 在解析请求体时会拒绝的值，例如带 `/` 的名字，或
  缺失、为 `null`、不是字符串的 `prompt_template`，
  从这条路由返回时是字段错误。超过 256 个字符的 `schedule`，
  或 41 年内不会触发的 schedule（`this schedule never fires`），同样是字段错误。
  结果是 `{valid, errors, next_runs}`：`errors` 列出 `{field, message}` 条目，
  `next_runs` 存放接下来三次触发时间（按服务端本地时区；schedule 有错误时为空）。
  该路由不接受 `script` 字段，也不检查路径。
- `POST /flows` 创建一个流程（`201`）；需要 `museloop:write` 或 `museloop:admin`。请求体是
  `{name, schedule, agent_profile, provider, prompt_template, enabled}`。`enabled` 可选，
  默认为 `true`；`false` 会注册流程但不装配它。服务端只在定义通过校验之后
  才把 `<name>.flow.md` 写到 `MUSELOOP_HOME_DIR/flows` 下。
  - 请求体解析失败时返回 `422` 和 `{"detail": [{loc, msg, type}]}`，其中包括
    含 `/`、`\` 或 `..` 的名字，`schedule`、`agent_profile` 或
    `provider` 中的控制字符，以及空的 `agent_profile` 或 `provider`。
  - 定义校验失败时返回 `422` 和 `{"detail": {"errors": [{field, message}]}}`。
    不会写入任何东西。
  - 名字已注册，或新文件正是另一个流程注册所用的文件时返回 `409`。
    已有的文件和行保持不变。服务端会先报告定义错误，再报告名字冲突。
  - 注册文件时遇到其他任何 `ValueError`，返回 `422` 并在 `detail` 里给出消息字符串；
    存储失败返回 `500`。
- `PUT /flows/{name}` 就地编辑一个流程（`200`）并返回它；需要 `museloop:write` 或
  `museloop:admin`。请求体接受 `schedule`、`agent_profile`、`provider` 和 `prompt_template`，
  各自可选。任何其他字段（包括 `script`）都返回 `422`。服务端校验
  合并后的定义，通过临时文件加重命名的方式重写流程文件，然后更新
  该行。其他 frontmatter 键，比如 `script` 和 `engine`，会被保留，
  而 frontmatter 中的注释不会。已启用的流程会得到新的 `next_run`；已停用的流程保持
  停用。
  - 名字未知返回 `404`。
  - 合并后的定义无效时返回 `422` 和 `{"detail": {"errors": [{field, message}]}}`。
    不会写入任何东西。
  - 流程的文件不在 `MUSELOOP_HOME_DIR/flows` 下，或已不存在时返回 `409`。
    服务端不会碰这个文件。
- `DELETE /flows/{name}` 移除注册项，把流程文件留在原地。
- `POST /flows/{name}/enable`、`POST /flows/{name}/disable` 和 `POST /flows/{name}/run` 修改
  或运行一个已注册的流程；`run` 返回 `{executed}`。

参见[流程](flows.md)，包括
[对现有调用方的变更](flows.md#对现有调用方的变更)。

## PTY WebSocket 连接

连接到：

```text
/terminals/{terminal_id}/ws
```

该路径必须标识一个已存在的 terminal。被接受的连接会授予
对该 terminal 的 PTY 的完全读写访问，包括命令输入。

### 鉴权

当 `MUSELOOP_AUTH_JWKS_URI` 或 `AUTH0_DOMAIN` 被设置时
（IdP 模式），或当 `MUSELOOP_AUTH_LOCAL_TOKEN` 单独被设置时（本地令牌
模式），鉴权被启用。在 IdP 模式下，握手要求一个有效的 bearer 令牌，
它授予 `museloop:write` **或** `museloop:admin`，与 `POST /terminals/{terminal_id}/input` 一致。
这些是既有的 museloop scope；单靠 `museloop:read` 不允许交互式
PTY 访问。在本地令牌模式下，bearer 必须与 `MUSELOOP_AUTH_LOCAL_TOKEN`
完全相等；匹配即携带完整 scope 集合。

把令牌放在 `Authorization` bearer 头里，或者对于无法设置该头的客户端，
放在 `token` 查询参数里。从头部提取的令牌
优先于查询参数。通过 Origin 检查并不等于提供了 bearer 令牌；
客户端必须自己提供。请不要把带令牌的 URL 写进日志，
并对远程连接使用 TLS。

当三个启用鉴权的变量都没有设置时，不需要令牌，
任何能访问该端口的调用方都拥有完全的 PTY 访问权。
客户端 IP 与 Origin 的限制在每种模式下都仍然生效。见
[鉴权配置](configuration.md#认证auth仅环境变量)。

### 客户端访问边界

默认只允许被识别为 `127.0.0.1`、`::1` 或
`localhost` 的回环客户端。`MUSELOOP_WS_ALLOWED_CLIENTS` 把逗号分隔的客户端
IP 地址或主机名加进这份允许名单。字面的 `*` 会禁用
客户端 IP 限制。无法确定对端地址的握手会被拒绝，除非设置了 `*`：
无法归因的对端会失败关闭，它不会跳过这项检查。
固定版本的 uvicorn 从不会让对端为空（它的 proxy-headers 中间件
即便对空的或畸形的转发值也会把它重写成主机/端口对），
所以这条防护针对的是其他 ASGI server 或中间件，而不是默认部署。

添加客户端或使用 `*` 会扩大能触达 PTY 握手的人群；但它
不会绕过启用中的鉴权。鉴权关闭时，
同时通过 Origin 检查的客户端会获得完全的 PTY 读写访问权。
任何这类允许名单的改动都应视为安全边界改动，不要把该
端点暴露到不可信网络上。相关的服务端设置见
[网络配置](configuration.md#网络network仅环境变量)。

### 帧与消息

服务端发送包含原始 PTY 字节的二进制 WebSocket 帧。

客户端在文本帧里发送 JSON：

```json
{"type":"input","data":"ls -la\n"}
```

`input` 消息把 `data` 里的 UTF-8 字符串写入 PTY。

```json
{"type":"resize","rows":24,"cols":80}
```

`resize` 消息改变 PTY 的尺寸。缺失的值默认为 24
行、80 列。

### 关闭结果

客户端 IP、Origin 和鉴权的拒绝发生在 WebSocket
升级之前。它们以 `403` 拒绝 HTTP 握手，而不是投递一个
WebSocket 关闭帧。处理程序使用这些服务端侧的拒绝码：

- `4003`：客户端在允许的客户端 IP 集合之外。
- `4403`：浏览器 Origin 不被允许。
- `4401`：鉴权已启用而令牌缺失、无效，或者
  既未授予 `museloop:write` 也未授予 `museloop:admin`。

连接被接受之后：

- `4003`：terminal/后端目标元数据无效。
- `4004`：terminal 不存在，或后端无法附着到它。
- 正常的查看者断开会分离该查看者并保留会话。

格式错误的 JSON、缺失的输入数据、不支持的消息类型，以及其他
转发错误，目前没有文档化的稳定应用层关闭码。
