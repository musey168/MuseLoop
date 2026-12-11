# 配置

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 把用户配置集中存放在单个文件 `~/.aws/museloop/settings.json` 中。这把原先分开的两个文件（`settings.json` 和 `config.json`）合并成了一套统一的 schema，并通过同一条优先级链解析：

```
CLI flag  >  MUSELOOP_* environment variable  >  settings.json  >  built-in default
```

`ConfigService`（`services/config_service.py`）是这条优先级链背后唯一的读写入口。`agents`、`skills`、`server`、`memory`、`terminal` 和 `apps` 已经全部接通：在 `settings.json`（或对应的 `MUSELOOP_*` 环境变量）中设置这些部分的任何键，都会产生真实的运行时效果。`network` 和 `auth` 目前只有 schema、尚未生效——参见下文相应章节以及环境变量参考中的「仅环境变量」提示。

> `.env` 文件处理（`utils/env.py`、转发的 provider 环境变量）属于另一块独立的、超出本文范围的功能——不受本文影响。

<a id="data-directory-museloop_home_dir"></a>

## 数据目录（`MUSELOOP_HOME_DIR`）

所有 museloop 状态都存放在单一的基础目录下，默认是 `~/.aws/museloop`：SQLite 数据库、日志、FIFO、memory、`agent-store` / `agent-context` 配置目录、skills、工作流临时空间，以及 `settings.json` 本身。

设置 `MUSELOOP_HOME_DIR` 环境变量即可迁移整棵目录树：

```bash
export MUSELOOP_HOME_DIR="$HOME/.museloop"
```

所有派生路径都由该值解析得出，因此一次覆盖就能搬走全部内容——除下文提到的两个例外。`MUSELOOP_HOME_DIR` 只读取一次，即 museloop 的 `constants` 模块首次被导入时（与 `MUSELOOP_AGENTS_DIR` 相同的约定），所以要在启动 `museloop-server`、MCP server 或任何 `museloop` 命令**之前**导出它。所有 museloop 进程必须解析到同一个位置。每个 `MUSELOOP_HOME_DIR` 最多只能运行一个 `museloop-server`：服务器在其生命周期内持有该目录下 `server.lock` 的独占 `flock`，第二个针对同一目录启动的服务器（即便换了端口）会拒绝启动，并指出占用它的进程（#406、#709）；要运行第二个服务器，必须给它自己的 `MUSELOOP_HOME_DIR` 和 `--port`。空值或纯空白值视为未设置，`~`（波浪号）会被展开。

**何时使用它。** 某些环境会在操作系统层面限制或以沙箱方式管控对 `~/.aws` 的访问，以保护 AWS 凭据。由于 museloop 的数据默认就存在那里，包括它在 `handoff` 期间读取的 agent 配置，因此被锁死的 `~/.aws` 会让 museloop 无法读取自己的数据（此时 `handoff` 会以 `Permission denied` 失败）。把 `MUSELOOP_HOME_DIR` 迁到 `~/.aws` 之外，可以在保留这些凭据保护的同时让 museloop 继续工作。若只是*客户端*一侧被锁死（例如某个 agent CLI 对其 MCP server 做了沙箱管控，而 `museloop-server` 正常运行），那么 `assign` 和 `handoff` 会自动从 `museloop-server` 获取所需的 agent 配置，这种情况下不需要迁移。

**安全提示。** 迁移到 `~/.aws` 之外时，请选择一个专用目录，不要设置为全局可读，也不要与其他用户共用。museloop 会以仅属主可访问的权限（模式 `0700`）创建其基础目录以及日志/FIFO 子目录，并会对已存在的基础目录尽力执行一次 `chmod`，但所选的父路径同样应当保持私密，因为终端日志可能捕获到密钥和 token。

**例外。** 有两类 provider 专用的配置目录**不**遵循 `MUSELOOP_HOME_DIR`：

- `~/.aws/opencode`（OpenCode provider 配置，在 `constants.py` 中通过 `OPENCODE_CONFIG_DIR` 管理）——OpenCode 在启动时通过环境变量得知其配置位置；后续可以重新指向别处。
- provider 原生的 agent 目录（`~/.kiro/agents`、`~/.copilot/agents`）——有意分开，因为每个 provider 都独立管理自己的 agent 安装路径，不随 museloop 的数据树。

## settings.json 结构（schema）

```json
{
  "agents": {
    "dirs": {
      "kiro_cli": "~/.kiro/agents",
      "claude_code": "~/.aws/museloop/agent-store",
      "codex": "~/.aws/museloop/agent-store",
      "museloop_installed": "~/.aws/museloop/agent-context"
    },
    "extra_dirs": [],
    "disabled_dirs": [],
    "roles": {}
  },
  "skills": {
    "extra_dirs": []
  },
  "server": {
    "mcp_request_timeout": 30,
    "event_bus_max_queue_size": 1024,
    "provider_init_timeout": 60,
    "startup_prompt_handler_timeout": 20,
    "state_buffer_max": 32768
  },
  "memory": {
    "enabled": true,
    "compile_mode": "llm",
    "flush_threshold": 0.85,
    "explain_enabled": true,
    "non_accessing_inspection": true,
    "lifecycle": {"enabled": false},
    "relationships": {"content_links": false},
    "supersede": {"auto": false},
    "compile_timeout_s": 120.0
  },
  "terminal": {
    "backend": "tmux",
    "herdr_session": "museloop",
    "herdr_auto_start": true,
    "herdr_app_session": "museloop",
    "keep_finished": {
      "enabled": false,
      "idle_window_minutes": 60,
      "max_per_session": 5,
      "on_cap": "teardown_oldest"
    }
  },
  "apps": {
    "enabled": false,
    "static_dir": null
  },
  "network": {
    "allowed_hosts": [],
    "cors_origins": [],
    "ws_allowed_clients": []
  },
  "auth": {
    "jwks_uri": "",
    "audience": "",
    "issuer": ""
  },
  "logging": {
    "level": "INFO"
  },
  "ephemeral": {
    "enabled": false,
    "allow_runtime_in_workflows": false,
    "allowed_providers": ["claude_code"]
  },
  "decisions": {
    "points": {
      "model.route": {"state": "off", "decider": "fixed_table"},
      "effort.route": {"state": "off", "decider": "fixed_table"}
    },
    "on_timeout_ms": 1000,
    "confidence_threshold": 0.7,
    "retention_days": 90
  },
  "model_tiers": {},
  "kiro": {
    "v3_allow_unverified_versions": false
  }
}
```

每个顶层键都是可选的——不打算覆盖的段落/键直接省略即可；`ConfigService` 会填入内置默认值。
`ephemeral`、`decisions`、`model_tiers` 和 `kiro` 这几个块是在 `ConfigService` 之外读取的。关于每个 `ephemeral` 键，见下文
[临时 agent（`ephemeral`）](#临时-agentephemeral)，关于 `decisions` 和 `model_tiers` 见
[启动决策](decisions.md#设置)，关于 `kiro` 见
[Kiro v3（`kiro`）](#kiro-v3kiro)。

## `museloop config` 命令行

```bash
museloop config get terminal.backend       # resolved value (env/file/default applied)
museloop config set terminal.backend herdr # persist to settings.json
museloop config list                       # every known key, resolved
museloop config path                       # absolute path to settings.json
```

## 各配置段

<a id="agents-agents"></a>

### Agent 配置（`agents`）

museloop 按以下顺序扫描多个目录来发现 agent 配置（先匹配到的胜出）：

1. **本地存储** —— `~/.aws/museloop/agent-store/`
2. **provider 专用目录** —— `agents.dirs`，按 provider 区分
3. **额外自定义目录** —— `agents.extra_dirs`
4. **内置存储** —— 随 museloop 包一起分发

| 键 | Provider | 默认路径 |
|-----|----------|-------------|
| `kiro_cli` | Kiro CLI | `~/.kiro/agents` |
| `claude_code` | Claude Code | `~/.aws/museloop/agent-store` |
| `codex` | Codex | `~/.aws/museloop/agent-store` |
| `museloop_installed` | museloop Installed | `~/.aws/museloop/agent-context` |

可以通过 REST API、Web 界面设置页、`museloop config set agents.dirs.<provider> <path>`，或直接编辑 `settings.json` 来覆盖。只有明确指定的 provider 会被更新，其余保持默认值。

`agents.disabled_dirs` 列出用户已**关闭**的配置目录（默认目录或额外目录）：被禁用的目录仍会显示在设置页中，但在扫描和加载 agent 配置时会被跳过，因此其中的配置会退出有效集合，而路径本身不会被删除（GH #280/#281）。只接受与已配置目录匹配的路径；条目会用扫描器所用的同一套路径归一化规则来校验（`~`、尾部斜杠和符号链接都算匹配）。可以通过 Web 界面的设置开关、`museloop config set agents.disabled_dirs '[...]'` 或 `settings.json` 来管理它。

`agents.roles` 定义自定义的 [role](../../CODEBASE.md) → `allowedTools` 组合，叠加在内置的 `supervisor` / `reviewer` / `developer` / `workflow_scout` 角色之上。

<a id="ephemeral-agents-ephemeral"></a>

### 临时 agent（`ephemeral`）

创建以及由创建者发起启动都需要显式开启。`assign` 和 `handoff` 会从创建者所在的终端启动归属于创建者的临时名称。
只有 JSON `true` 才会启用该能力。agent 只有在其 museloop MCP 连接重启后才会看到它：重新连接（在 Claude Code 中用 `/mcp`，然后重连 museloop server）或重启该
agent 的终端。

| 配置项 | 默认值 | 说明 |
|---------|---------|-------------|
| `enabled` | `false` | 启用临时 agent 的创建、认领以及仅属主可用的 HTTP 启动。 |
| `allow_runtime_in_workflows` | `false` | 允许从已录制为活动状态的 YAML 或脚本工作流步骤中创建。检测结果仅供参考；被委派的子 agent 不会被匹配。非布尔值的非法取值会让创建、认领和启动一律以 `policy_config_error:allow_runtime_in_workflows` 失败。 |
| `allowed_providers` | `["claude_code"]` | 允许用于创建的 provider；每次认领时都会重新校验。Codex 和 Kiro（`kiro_cli`）需要运维人员显式开启。 |
| `max_brief_bytes` | `8192` | brief 归一化后的最大 UTF-8 字节数。 |
| `pending_ttl_seconds` | `900` | 在认领时检查；过期的名称在被触碰或被清扫时回收。 |
| `claim_lease_seconds` | `60` | 从认领到创建终端的租约。当 `model_tier`、`effort` 或 `provider` 被设为 `"auto"` 时，它必须至少为 `n * decisions.on_timeout_ms / 1000 + 30`，其中 `n` 是被设为 `"auto"` 的字段数，包含 `provider`。 |
| `max_depth` | `1` | 仅支持整数 1；临时 agent 的调用方不能再创建临时 agent。 |
| `min_tier` | `null` | 可选的最低模型档位；不得超过 `max_tier`，并且需要一个不低于它的 `default_tier`。 |
| `max_tier` | `null` | 最高模型档位；设置上限需要一个不高于它的默认值，以及从下限起每个允许档位和允许 provider 的映射。 |
| `default_tier` | `null` | 规格中未指定 `model_tier` 时使用的模型档位，在创建时解析一次，且必须为每个允许的 provider 提供映射。 |
| `min_effort` | `null` | 可选的最低推理强度；不得超过 `max_effort`，并且需要一个不低于它的 `default_effort`。 |
| `max_effort` | `null` | 最高推理强度；设置上限需要一个不高于它的默认值。 |
| `default_effort` | `null` | 规格中未指定 `effort` 时使用的推理强度，在创建时解析一次。 |
| `provider_route` | `{"equivalent": []}` | 决策器在 `provider: "auto"` 规格下可择其一，彼此不相交的 provider 集合。每个集合列出两个或更多受支持的 provider，`provider.route` 可路由到它们（暂不支持 `kiro_cli`），且不得把仅供参考的 provider 与强制型或沙箱型 provider 混在一起；其他任何组合都会让所有创建和认领以 `policy_config_error:provider_route` 失败。以当前的 provider 集合，没有任何一个集合能通过校验。暂定（#1099）。 |
| `child_may_delegate` | `false` | 允许使用已有的临时委派/工作流工具；永远不允许临时 agent 的调用方再创建临时 agent。 |
| `max_live_per_session` | `0` | 单个会话可持有的待处理、已认领和已启动名称数量的上限开关。`0` 表示不限；例如 `32` 适合舰队式的 supervisor。已回收和已过期的待处理名称不计入。 |
| `launch_grace_seconds` | `600` | 周期性清扫在绑定之后等待多久，才回收那些没有终端记录的已启动名称。启动时的清扫不等待。没有记录行的存活文件也必须达到这个时长，任何清扫才会删除它们。 |
| `sweep_interval_seconds` | `300` | 周期性清扫之间的间隔秒数，最多一天。 |
| `retention_days` | `14` | 已回收名称的归档与注册表行保留多少天，仅在其终端文件和存活文件都消失之后才起算。 |

策略上限、模型档位与推理强度策略以及生命周期清理，见 [临时 agent](ephemeral-agents.md)。
除测试外，请保持该功能关闭。

<a id="kiro-v3-kiro"></a>

### Kiro v3（`kiro`）

仅运维人员可用，直接从 `settings.json` 读取（没有环境变量覆盖）。暂定（#1167）。

| 配置项 | 默认值 | 说明 |
|---------|---------|-------------|
| `v3_allow_unverified_versions` | `false` | 只有 JSON `true` 才允许在 kiro-cli 版本仍处于*待运维验证*状态时启动 Kiro v3，便于运维人员在其上执行实机核对清单。它本身绝不会放行未列入清单的版本，其他所有 v3 检查依然生效。每次放行的启动都会记录一条警告，并附带一条 `launch_notes` 条目。除此之外请保持关闭。 |

只有 `kiro.v3_admission: "observed"` 才会为符合条件、未列入清单的版本在封存主目录辅助路径上启用[观察式准入](kiro-cli.md#观察准入仅操作员)；已安装 agent 的启动以及其他任何设置值都保持严格准入。

参见 [Kiro v3（预览）](kiro-cli.md#待验证版本仅操作员)。

<a id="skills-skills"></a>

### 技能（`skills`）

Skills（通过 `load_skill` MCP 工具按需加载）按以下顺序发现：

1. **全局 skill 存储** —— `~/.aws/museloop/skills/`
2. **额外自定义目录** —— `skills.extra_dirs`

`skills.extra_dirs` 让你可以把某个项目的 skills 留在项目仓库里（例如 `<repo>/.museloop/skills`），注册该目录，而不必把每个 skill 复制或符号链接进全局存储。

<a id="server-server"></a>

### 服务端（`server`）

museloop 运行时使用的超时与缓冲区大小。所有取值都有安全的默认值——只有在遇到超时或队列溢出时才需要覆盖。

| 配置项 | 默认值 | 说明 |
|---------|---------|--------------|
| `mcp_request_timeout` | `30` | 等待 MCP server 进程与 museloop API 之间 HTTP 调用完成的秒数。不适用于那些只有在 provider 初始化完成后服务器才应答的创建请求（`museloop launch` 不带 `--headless`、`museloop agent handoff`、`launch_agent` app 手势、`museloop-ops` 的 `launch_session` 不带消息）；这类等待改由 `provider_init_timeout` 决定大小。 |
| `event_bus_max_queue_size` | `1024` | 内部事件总线中每个订阅者队列最多缓冲的事件数。 |
| `provider_init_timeout` | `60` | 等待 CLI agent 到达 IDLE 的秒数。在 Kiro v3 上，它还决定了首个任务前等待 MCP server 加载完成的时长——见 [museloop 等待 MCP server 多久](kiro-cli.md#museloop-等待-mcp-服务器多久)。它同时也是启动提示处理器（Claude Code、Kimi、Antigravity、Codex）可运行的硬性总时长上限；当达到该上限时，或就绪等待之后，若屏幕上仍有信任/更新对话框（或短暂等待后仍在重绘中的启动弹窗），Codex 会初始化失败。可以通过 agent 配置里的 `provider_init_timeout` 按配置覆盖——见 [Agent 配置格式](agent-profile.md#可选字段)。客户端进程也会读取该值，用来决定同步创建请求的等待时长，因此当两者不同时（例如通过 `MUSELOOP_API_HOST` 指向另一台主机的客户端），应当在客户端所在环境也设置它（而不只是 `museloop-server` 的环境）；`GET /health` 会报告服务器实际使用的取值。以这种方式启动失败时，museloop 会保留会话中已在运行的其他 agent（见 [启动过程中失败时](terminal-lifecycle.md#启动过程中失败时)）。 |
| `startup_prompt_handler_timeout` | `20` | 连续两个启动提示之间的空闲间隔秒数（例如工作区信任/绕过对话框、Kimi 的升级对话框、Antigravity 的信任/问卷对话框、Codex 的信任与更新对话框）。处理器每次应答提示后都会轮询并重置该计时器；它只在**第一个**提示被处理之后才开始计时，因此即使首个对话框来得比该值更晚（例如冷启动/容器化启动），也仍会被捕获——在任何提示出现之前，只有 `provider_init_timeout` 能限制等待时长。一旦至少处理过一个提示，若在这么多秒内没有新的提示，处理器就会退出。 |
| `state_buffer_max` | `32768` | `StatusMonitor` 为每个终端保留的原始终端输出字节数，用于原始路径的状态检测和 `GET /terminals/{id}/output`（`mode=full`）。这不是无限回滚缓冲——冗长、话多的会话会被截断到这个尾部窗口；如果仍处于待处理状态的提示在被读回之前就被挤掉了，就调大它。 |

<a id="memory-memory"></a>

### 记忆（`memory`）

| 配置项 | 默认值 | 说明 |
|---------|---------|--------------|
| `enabled` | `true` | memory 子系统的总开关。 |
| `compile_mode` | `"llm"` | `llm` 或 `append`。`append` 会完全跳过 LLM wiki 编译器。 |
| `parser.lenient` | `true` | 允许解析头部合法但缺少规范条目标题的原生主题。设为 `false` 可恢复旧版解析行为。 |
| `lifecycle.enabled` | `false` | 显式开启在注入时排除已生效的 supersede，以及召回时的降权/打标。嵌套在 `memory.lifecycle` 之下；环境变量覆盖为 `MUSELOOP_MEMORY_LIFECYCLE_ENABLED`。读取或校验出错时保持关闭。 |
| `injection.clear_on_empty` | `true` | 当一次成功的检索没有选中任何记忆时，把已有的受管 provider 块替换为一个带标记的空块。 |
| `injection.v1_fixes` | `true` | 启用项目别名遍历、分作用域裁剪，以及跳过超大注入的清理修复。 |
| `injection.write_project_files` | `false` | 显式开启在终端工作目录下写入旧式 provider memory 文件。默认情况下，museloop 通过首条消息或 provider 启动提示的路径投递记忆，并清理掉它之前写的项目文件块。 |
| `injection.mode` | `v1` | 用 `v2` 显式开启按任务排序的首条消息笔记。 |
| `injection.budget_chars` | provider 默认值 | 接受 `claude_code`、`codex`、`kiro_cli` 和 `default` 的 JSON 映射（Claude Code/Codex 为 3,000；Kiro CLI 为 2,000；其他 provider 使用 `default` 的 2,400）。取值必须在 151–20,000 之间。`museloop config get` 返回完整的生效映射，包括未显式指定 provider 的默认值。 |
| `injection.pinned_rules` | `[]` | 最多六条由运维人员撰写的一行规则（每条至多 300 字符）的 JSON 列表。 |
| `injection.lessons` | `false` | 在 v2 中最多包含五行 agent 反馈；`memory.learning_enabled=true` 也会开启 lessons。 |
| `ranking.default_sort` | `"recency"` | 查询召回的默认排序：`recency` 保留混合召回，`bm25` 则选择 BM25 优先的结果。无查询的列表仍按时间倒序。嵌套在 `memory.ranking` 之下。 |
| `relationships.content_links` | `false` | 显式开启在存储和修复时，把同作用域的 `[[wikilinks]]` 和手写的 `## See Also` 链接解析为生效的 `content_link` 关系。环境变量覆盖：`MUSELOOP_MEMORY_RELATIONSHIPS_CONTENT_LINKS`。缺失或跨作用域的目标保持未链接状态，并在 lint 中可见。关闭只影响之后的生产：`memory_related` 仍会显示既有的 human、compiler 和 content-link 边。 |
| `supersede.auto` | `false` | 显式开启在 append 模式下按版本锁定同键替换的汇报；链接永不触发 supersede。环境变量覆盖：`MUSELOOP_MEMORY_SUPERSEDE_AUTO`。见 [自动 supersede 与撤销](memory.md#自动取代与撤销)。 |
| `non_accessing_inspection` | `true` | 开启后，CLI 的 list/show 和 HTTP 的 GET 记忆视图会跳过访问计数。MCP 召回仍然计数；内部召回默认计数，但接受 `record_access=false`。环境变量覆盖：`MUSELOOP_MEMORY_NON_ACCESSING_INSPECTION`；读取出错时保持非访问检查开启。 |
| `explain_enabled` | `true` | 按需使用的诊断功能 `museloop memory list --query Q --explain`。环境变量覆盖：`MUSELOOP_MEMORY_EXPLAIN_ENABLED`（环境变量 > 文件 > 默认值）。它不改变召回默认值，也不控制 `sort_by="relevance"`。 |
| `flush_threshold` | `0.85` | 触发 memory 刷写的上下文占用比例。 |
| `compile_timeout_s` | `120.0` | wiki 编译调用的墙钟超时时间。 |
| `vault` | `{}` | 经校验的 Obsidian vault 源配置。`MUSELOOP_MEMORY_VAULT_ENABLED=false` 可以把它禁用，但不能启用一个缺失或被文件级禁用的配置。 |
| `learning_enabled` | `false` | 工作流自学习（通过 `report_outcome` / `/outcomes` 捕获结果）的显式开关。要求 `enabled=true`——memory 子系统关闭时学习强制关闭。环境变量覆盖：`MUSELOOP_MEMORY_LEARNING_ENABLED`。见 [自学习](self-learning.md)。 |
| `instruction_promotion_enabled` | `false` | 显式开启把强化后的经验提升到 agent 配置文件的开关（`museloop memory promote --apply`）。要求 `learning_enabled=true`（提升 ⊂ 学习 ⊂ memory）。环境变量覆盖：`MUSELOOP_MEMORY_INSTRUCTION_PROMOTION_ENABLED`。⚠️ 提升后的经验文本由 agent 生成：应用之前请把每次 promote 的差异当作不可信指令变更来审阅——见 [自学习](self-learning.md#阶段-2指令提升)。 |
| `workflow_journal_capture_output` | `false` | ⚠️ **与安全相关的显式开关，但作用范围比听起来更窄——请读下表下方的说明。** 它只管辖两处：**事件日志**的输出摘要，以及**诊断包**的输出摘录。开启后会把步骤输出文本加入这两处。它**不**控制 `workflow_run_step` 投影，后者在任何情况下都会无条件保留输出。被保留的文本有大小上限（见下文），并经共享的 `audit_log` 净化器处理——这是传输层面的卫生处理（剔除控制字符、限制大小），**不是**密钥脱敏：步骤输出中的凭据会被原样保留。 |
| `workflow_journal_output_cap_bytes` | `8192` | `workflow_journal_capture_output` 开启时对每段输出施加的字节上限；超出部分会被截断并加上共享的 `[…truncated]` 标记。刻意高于 `audit_log` 每字段 4 KiB 的上限，因为 worker 步骤的输出明显大于单个审计字段。必须 `>= 1`。 |
| `workflow_journal_retention_days` | `30` | 启动时保留清扫的时限：`started_at` 早于这么多天的运行会被清理（运行行、步骤、事件和 seq 高水位，一次级联完成）。**`0` 表示禁用该时限**（无限）——它并不意味着「全部过期」。必须 `>= 0`。 |
| `workflow_journal_retention_count` | `100` | 同一次清扫的运行数量上限：超出最近 N 条的运行会被清理。清理是**两个上限的并集**——哪个先匹配就移除哪个。**`0` 表示禁用数量上限**（无限）——它并不意味着「只保留零条运行」；两个上限都为 `0` 时清扫不做任何事。要删除某条具体运行，请改用 `DELETE /workflows/runs/{id}`。必须 `>= 0`。 |

> #### ⚠️ 无论 `workflow_journal_capture_output` 如何设置，步骤输出都会被保留
>
> 把该开关**关闭并不能阻止日志保存步骤输出。** `workflow_run_step` 投影会在每次
> 状态迁移时无条件持久化每个步骤完整的 `output_json` 和 `error` 文本，因为恢复路径和
> `{{steps.<id>.output.<field>}}` 模板都要回读它们——一旦加上开关门禁，两者都会坏掉。
> 每个已结束的步骤还会把最终答案存入 `result_json`（脚本步骤和 YAML 步骤都一样），
> 该内容经过密钥脱敏并限制在 32 KiB 以内；Web 界面的 Output 标签页会读取它。该开关
> 只管辖事件日志的输出摘要和诊断包中的摘录。
>
> 这些被保留的文本会由 `GET /workflows/runs/{run_id}` 完整返回。它唯一的保护是一道
> 作用域要求（`museloop:read`/`museloop:write`/`museloop:admin`），而这道要求**在未启用
> 认证时形同虚设**：既没有 IdP 也没有配置 `MUSELOOP_AUTH_LOCAL_TOKEN`（默认情况）时，
> 依赖检查会返回完整作用域集合而不做任何强制。因此默认配置的本地 museloop server 会把
> 步骤输出和错误文本返回给任何能访问其端口的客户端。
>
> 实际后果：
>
> - 把步骤的输出和错误文本视为**已保留且可读**，而不是被某个设置门禁管控的
>   内容。步骤回显的凭据会被原样存储、原样返回；`audit_log` 净化器只限制大小并剔除
>   控制字符，它不会识别密钥。
> - 要限制暴露面，请启用认证（让作用域门禁真正生效）、把保留上限收紧，并用
>   `DELETE /workflows/runs/{run_id}` 删除不再需要的运行。
> - 本表早先版本曾声称开关关闭时日志「只保存执行元数据……绝不保存提示文本或步骤输出」。
>   这一说法在涉及安全的方向上是错误的，上面已更正。

#### Obsidian 库（vault）

`memory.vault` 是针对单个受管 Obsidian vault 的可选文件级配置。它定义了 vault 根目录、
从 vault 相对文件夹到 memory 作用域的映射，以及归 museloop 所有的受管文件夹。环境变量
`MUSELOOP_MEMORY_VAULT_ENABLED` 只能禁用该配置；它无法配置根目录、文件夹映射或作用域。

完整的配置示例、上限、密钥门禁行为、安全模型和维护命令，见 [Obsidian Vault](obsidian-vault.md)。

<a id="terminal-backend-terminal"></a>

### 终端后端（`terminal`）

museloop 的默认后端是 [tmux](tmux.md)。[herdr](https://herdr.dev/) 是一个实验性的、需显式开启的替代方案——它是一个终端原生 agent 运行时，提供实时状态事件，而不需要 museloop 去轮询并对终端输出做模式匹配。

```json
{
  "terminal": {
    "backend": "herdr",
    "herdr_session": "my-session",
    "herdr_auto_start": true
  }
}
```

- `backend`：`"tmux"`（默认）、`"herdr"` [实验性] 或 `"herdr-app"` [实验性]（见 [Herdr app 后端](herdr-app.md)）。
- `herdr_session`：要连接的 herdr 会话名（默认 `"museloop"`）。
- `herdr_auto_start`：缺失时启动一个 herdr server（默认 `true`）。当由 systemd 托管 herdr
  时请设为 `false`；此时若配置的会话不可用，museloop 会立即失败。
- `herdr_app_session`：`herdr-app` 后端使用的 herdr-core（`hc`）会话（默认 `"museloop"`；环境变量 `MUSELOOP_HERDR_APP_SESSION`）。
- `spawn_mode`：`"window"`（默认）或 `"pane"`——决定 `assign` / `handoff` 创建的终端落在
  哪里。见 [在一个窗口里观察整个舰队](#在一个窗口里观察整个舰队)。
- `pane_window`：`spawn_mode: "pane"` 所共享的窗口（默认 `"museloop-agents"`）。
  会话中的第一个窗格终端会创建它；无需预先存在任何东西。
- `pane_layout`：每次创建后该窗口如何重新排布——`"tiled"`（默认）、`"even-vertical"`、
  `"even-horizontal"` 或 `"none"`。见 [选择布局](#选择布局)。
- `keep_finished`：保留已结束的子 agent，以便查看它们做了什么，适合工作坊和调试。默认关闭；
  用 `museloop config set terminal.keep_finished.enabled true` 开启。它的四个键（`enabled`、
  `idle_window_minutes`、`max_per_session`、`on_cap`）、清理这些保留 agent 的回收器，以及哪些
  内容保持不变，见 [保留已结束的 agent](terminal-lifecycle.md#保留已完成的智能体用于工作坊与调试)。
  非法取值会被 `museloop config set` 拒绝；若已存在于文件中，则会被记录日志并按关闭处理。
  它没有对应的环境变量。

在不动 `settings.json` 的情况下为单次运行选择后端：

```bash
museloop-server --terminal herdr
```

`--terminal`（CLI 标志）优先于 `MUSELOOP_TERMINAL_BACKEND`（环境变量），后者优先于
`terminal.backend`（文件），后者优先于 `"tmux"` 默认值——即标准优先级链。herdr 特有的安装、
查看/接入和故障排查，见 [herdr.md](herdr.md)。

<a id="watching-a-fleet-in-one-window"></a>

#### 在一个窗口里观察整个舰队

默认情况下每个终端都独占一个 tmux 窗口，因此要观察多个 agent 就得来回切换窗口，走神的
agent 很容易被漏掉。`spawn_mode: "pane"` 改为把每个终端放进同一个窗口作为窗格，这样整支
舰队一览无余，并且可以在 agent 所在的位置直接打断它。每次创建后窗格会重新平铺，因此随着
舰队扩张，窗口依然保持可读。

```json
{
  "terminal": {
    "spawn_mode": "pane",
    "pane_window": "museloop-agents",
    "pane_layout": "tiled"
  }
}
```

<a id="choosing-a-layout"></a>

#### 选择布局

`pane_layout` 指定的是排布方式，而不是切分方向。没有单独的切分方向设置，因为
`select-layout` 会覆盖窗格的切分方向：横向切分、再排布为 `even-vertical`，窗格照样是纵向
堆叠的。切分本身仍遵循该布局的轴向，因为 tmux 在*被切分*的那条轴上空间不足时会拒绝切分，
而不是按布局最终选定的轴来判断。

| `pane_layout` | 排布 | 适用场景 |
|---|---|---|
| `tiled`（默认） | 网格，每次创建后重新平衡 | 观察一支舰队——它容纳的窗格最多 |
| `even-vertical` | 通栏的行 | 输出很宽；阅读长行比 agent 数量更重要 |
| `even-horizontal` | 通高的列 | 并排跟踪少量 agent 的回滚输出 |
| `none` | tmux 自身的行为——每次切分把上一个窗格一分为二 | 你自己来布置这个窗口 |

布局还决定了窗口装满之前能容纳多少 agent，装不下的那个会单独成为一个窗口并给出警告。
`tiled` 容纳的数量遥遥领先，因为它沿两个方向增长；`even-vertical` 和 `even-horizontal`
受限于窗格沿某个轴所需的行数或列数；`none` 最少，因为每次切分都会把来源窗格一分为二。

在小尺寸终端上这个上限比看上去更低，而且不是固定数字——它会随窗口大小、tmux 版本以及
`tmux.conf` 中任何占掉一行的配置（如状态栏或窗格边框）而变化。请针对具体环境实测，
而不要相信某个数字：

```bash
# -L keeps this off the server your own sessions live on; the name is unique to
# this run, nothing past the && happens unless this run created the session, and
# the cleanup names that session rather than tearing the server down.
s="museloop-cap-$$"
tmux -L museloop-cap new-session -d -s "$s" -x 80 -y 24 && {
  while tmux -L museloop-cap split-window -v -t "$s" 2>/dev/null; do
    tmux -L museloop-cap select-layout -t "$s" even-vertical >/dev/null
  done
  tmux -L museloop-cap list-panes -t "$s" | wc -l
  tmux -L museloop-cap kill-session -t "$s"
}
```

`tiled` 是默认值，因为舰队正是窗格模式的用途所在；其他布局是用容量换取一种适合更少
agent 的形状。

共享窗口的终端无法靠窗口名来区分，因此每个窗格都把它的终端名放在 `@museloop_terminal`
窗格选项中，所有查找都通过它来解析。只在窗格作用域设置该选项——窗格选项会从窗口选项
继承，全局设置会让每个窗格都应答同一个名字。

窗口显示的也是这个名字。第一个窗格终端会为 `pane_window` 打开 `pane-border-status`，并用
标记来格式化边框，于是每个窗格都标注着其中运行的终端。之所以读取标记而不是窗格标题，
是因为窗格里的程序可以自行设置标题：TUI 这样做的 agent 会把基于标题的标注变成它想要的样子，
而标记不在它的可控范围内。

这两个选项只在 `pane_window` 上设置，并且仅当该窗口自身没有 `pane-border-status` 时——
这样你自己布置的窗口会保留自己的边框，`pane-border-status off` 会保持关闭，而在这项功能
出现之前由 museloop 打开的窗口，会在下一次往里创建窗格时得到标注，而不是永远没有标注。
你手动切分出来的窗格没有标记，会用它的序号来标注。每个标注占一行，这部分行数要算进上面
说的容量里。

`pane_window` 不必事先存在：会话中的第一个窗格模式终端会创建它并占用它的第一个窗格，
之后的终端则切分该窗口。

一个窗口能容纳的窗格数有限，超过后 tmux 会因空间不足而拒绝。那种终端会改为单独成为一个
窗口，并给出警告——创建本身不算失败。其他失败（例如名字已被占用、工作目录被拒绝）会被
如实报告，而不是绕过去。

这个名字是标签，不是经过认证的身份：任何能访问该 tmux socket 的东西都能设置同样的标记。
这里 agent 之间并没有相互隔离，因此这与后端的其他部分保持一致，并未引入新的暴露面。

<a id="browser-terminals-in-pane-mode"></a>

#### 窗格模式下的浏览器终端

对窗格模式的 agent 打开网页终端（Workspace 标签页，或 Agents 标签页的浮层）会显示**整个**
`pane_window`——所有 agent 的窗格平铺排布，并选中该 agent 所在的那个窗格。因此，同一
窗口中两个不同 agent 的网页终端显示的是同一个平铺窗口，而不是各显示一个 agent；窗口模式下
每个终端才有自己独立的窗口。

**按键**只会到达该终端所属的那个 agent。tmux 每个窗口只有一个活动窗格，而不是每个客户端
一个，因此 museloop-server 在转发每次输入之前都会先选中该终端的窗格，并一直持有该窗口
直到 tmux 读完输入，于是一个终端中的粘贴和另一个终端中的按键不会互相穿插。以 Escape、
Alt+[、Alt+] 或 Alt+Shift+P 结尾的输入会多占用一会儿该窗口：tmux 会把它们当作不完整的
按键，直到它的 `escape-time` 超时（自 tmux 3.5 起默认为 10 ms，之前为 500 ms），以防后面
还有转义序列，然后才把它交给当前活动的窗格。（Alt+Shift+P 只有在终端刚接入后的头几秒里
才是不完整按键，此时 tmux 正在等待它自己某个终端查询的回答；之后它每次都会占用该窗口，
代价只是下面那段短暂等待。）所以在按下这类按键之后，同一窗口上的其他网页终端要等一会儿
才能发送下一个按键，而在此期间于该窗口上打开的终端，也只会在之后才选中自己的窗格。这段
等待持续到发送方终端最后一次此类按键之后 `escape-time` 走完为止，至少计为 500 ms。因此在
`escape-time` 为 500 ms 或更短（tmux 默认值）时，单次此类按键之后大约是半秒；`escape-time`
更长时，就等那么久。发送方终端持续按下这类按键时（例如一直按住 Escape），等待还会更久。
发送方的下一个按键不会提前结束等待：museloop-server 无法判断该按键是在补完转义序列还是在
延长它，而 tmux 的计时器从第一个字节起就一直运行。发送该按键的终端本身不等待。窗格无法
选中的输入会被丢弃，而不是发给当前活动的那个窗格；找不到自己窗格的终端则不会被接入。

**鼠标**的行为与在 tmux 中一致：点击或滚轮作用于指针下的窗格，哪怕是别的 agent 的窗格。
点击会把该窗格变为活动窗格，而你的下一个按键又会回到你自己的 agent。滚轮会作用于指针
下窗格里的程序——如果该程序使用鼠标，或者（自 tmux 3.6 起）处于备用屏幕（多数全屏 agent
CLI 都是如此）。否则它会把该窗格切入复制模式，在那里按键会被当作复制模式命令读取，因此
以这种方式滚动的 agent 在复制模式结束前看不到发给它的输入：在该 agent 的终端里按 `q`
（或一直滚回底部）。

有一种情况超出 museloop-server 的能力范围：在 museloop-server 选中窗格与 tmux 读取输入
之间的瞬间，从接入同一窗口的真实终端里手动选中另一个窗格。如果你一边从真实终端驱动
窗格模式的 agent、一边从浏览器向它们输入，请改在另一个窗口中操作，或使用窗口模式。

### MCP Apps（`apps`）

默认关闭。该开关管辖的 `ui://museloop/*` MCP App 资源面，见 [../src/museloop/ext_apps/apps.py](../../src/museloop/ext_apps/apps.py)。

| 配置项 | 默认值 | 说明 |
|---------|---------|--------------|
| `enabled` | `false` | 启用 MCP Apps 功能面（仪表盘/agent/事件流视图 + app 工具 + 拓扑组件）。 |
| `static_dir` | `null` | 覆盖内置的 `apps_static/` 目录（否则会自动尝试随包发布或开发树中的位置）。 |

<a id="network-network--env-var-only"></a>

### 网络（`network`）——仅环境变量

> **`settings.json` 中的 `network.*` 键目前只有 schema，尚无运行时效果。** `constants.py` 在导入时
> 就把 `CORS_ORIGINS` / `ALLOWED_HOSTS` / `WS_ALLOWED_CLIENTS` 构建成模块级列表，而 Starlette 的
> CORS/TrustedHost 中间件在服务器启动时只实例化一次，并持有这些列表对象的引用
> （`add_local_cors_origins` 依赖这一引用语义）。实际被读取的只有 `MUSELOOP_ALLOWED_HOSTS` /
> `MUSELOOP_CORS_ORIGINS` / `MUSELOOP_WS_ALLOWED_CLIENTS` / `MUSELOOP_WS_ALLOWED_ORIGINS` /
> `MUSELOOP_FORWARDED_ALLOW_IPS` 这些环境变量——直接读自 `constants.py`，不经过 `ConfigService`。
> 要把它们纳入统一配置，需要为中间件的列表引用提供实时失效机制，或者重构中间件的接线方式；
> 两者都超出了本次改动的范围。

`museloop-server` 默认是仅本机服务。这些环境变量是**扩展**（而非替换）内置的仅回环默认值，
因此即使设置了它们，回环访问依然保留。

| 环境变量 | 扩展的对象 | 使用场景 |
|---|---|---|
| `MUSELOOP_ALLOWED_HOSTS` | `ALLOWED_HOSTS`（`TrustedHostMiddleware` 的 Host 头白名单） | 用非 localhost 主机名的反向代理挡在 museloop-server 前面。 |
| `MUSELOOP_CORS_ORIGINS` | `CORS_ORIGINS`（CORS 允许的浏览器来源） | 从非默认端口或非默认来源提供 Web 界面。 |
| `MUSELOOP_WS_ALLOWED_CLIENTS` | `WS_ALLOWED_CLIENTS`（允许接入 PTY WebSocket 的客户端 IP） | 在 Docker 内运行 `museloop-server`（宿主浏览器经桥接 IP 访问）。 |
| `MUSELOOP_WS_ALLOWED_ORIGINS` | `WS_ALLOWED_ORIGINS`（额外允许接入 PTY WebSocket 的浏览器 `Origin`） | 从来源（Origin）与 museloop-server 主机**不同**的页面提供终端查看器（独立的反向代理主机名或仪表盘）。 |

> **安全提示：** 一个被接受的 WebSocket PTY 连接，等于获得对运行中 agent 终端的完全
> 读写权限。当通过 `MUSELOOP_AUTH_JWKS_URI` 或 `AUTH0_DOMAIN` 启用认证时，接入需要一个
> 有效的 bearer token，并授予 `museloop:write` 或 `museloop:admin`。这些是既有的 museloop
> 作用域；仅有 `museloop:read` 是不够的。两个变量都未设置时，不需要任何 token。
> 只把确实信任的客户端 IP 加入 `MUSELOOP_WS_ALLOWED_CLIENTS`，并且不要把该端点暴露给
> 不受信任的网络。认证不能替代客户端 IP 或 Origin 检查，放宽任何一个白名单也不能绕过
> 认证。相关配置、token 传递方式和拒绝结果，见 [认证设置](#认证auth仅环境变量)
> 和 [PTY WebSocket 约定](api.md#pty-websocket-连接)。
>
> 该端点还会强制执行 **Origin** 检查，以阻止跨站 WebSocket 劫持（CWE-1385）：与
> museloop-server 主机不同源（且不在 `MUSELOOP_WS_ALLOWED_ORIGINS` 中）的浏览器页面会被
> 拒绝。同源查看器——包括内置 UI、以 `uvicorn museloop.api.main:app` 方式部署的导入式
> 应用，以及动态反向代理/Codespaces 主机名——无需额外 Origin 配置即可通过该检查，因为
> 检查接受任何 authority 与请求 `Host` 相同的 `Origin`（`Host` 本身由 `TrustedHostMiddleware`
> 校验）。通过该检查并不能在启用认证时绕过 token 要求。`MUSELOOP_WS_ALLOWED_ORIGINS` 只用于
> *真正的跨源*查看器；字面量 `*` 会关闭 Origin 检查。注意 `MUSELOOP_CORS_ORIGINS="*"`
> **不会**关闭它——PTY 访问比普通的 CORS 读取更敏感，因此专用开关是
> `MUSELOOP_WS_ALLOWED_ORIGINS="*"`。

<a id="auth-auth--env-var-only"></a>

### 认证（`auth`）——仅环境变量

> **`settings.json` 中的 `auth.*` 键目前只有 schema，尚无运行时效果。** `security/auth.py` 才是
> 真正的认证*执行*边界（而非用户体验层面的开关），本次改动刻意让它继续直接用
> `os.getenv` 读取，以免改变安全关键的解析行为。下面只认这些环境变量。

认证核心默认关闭；见 [security/auth.py](../../src/museloop/security/auth.py)。认证通过两种
显式开启的模式之一激活：

- **IdP 模式** —— 设置了 `MUSELOOP_AUTH_JWKS_URI`（或 `AUTH0_DOMAIN`）。bearer token 是 RS256 JWT，会针对 IdP 的 JWKS 校验（签名、签发方、受众、有效期）；作用域来自 token 的声明。
- **本地 token 模式** —— 没有 IdP，但设置了 `MUSELOOP_AUTH_LOCAL_TOKEN`。对每个受作用域管控的路由、PTY WebSocket 握手和 AG-UI 流，都必须以 bearer 形式提供该值（`Authorization: Bearer <token>`，或在无法设置请求头时使用文档中说明的查询参数）；该值在去除首尾空白后比较，空白值表示认证保持关闭。匹配成功即授予完整作用域集合；缺少或不匹配则以 HTTP 401 拒绝（WebSocket 上为关闭码 4401）。比较是恒定时间的。这是与他人共用同一台工作站时，运维人员唯一的控制手段：一个导出的环境变量既开启执行，又充当 museloop 自身客户端（MCP server 和编排辅助工具）转发的凭据，因此其他东西都不需要配置。这一设计带来两点。它是**全有或全无**的：共享密钥不携带声明，匹配成功即授予全部作用域，不存在只读的本地 token；当需要 `museloop:read` 但不需要 `museloop:write` 时，请使用 IdP。而且这份凭据**会被每个 agent 窗格继承**：服务器把自己的 `MUSELOOP_*` 环境复制到每个新建的 tmux 窗格，好让窗格内的 `museloop-mcp-server` 能认证自己的调用，这意味着任何 agent 进程都能读到 `MUSELOOP_AUTH_LOCAL_TOKEN`。这不会让 agent 获得它本来没有的 API 访问权（默认姿态是未认证），但确实把这个 token 变成了可能被攻陷的 agent 外泄的东西。如果某个 agent 窗格曾暴露给你不希望其持有写权限的不可信输入，请轮换该 token。

> **默认姿态。** 三个变量都未设置时，API 完全不做认证或授权：每个作用域依赖都返回完整
> 作用域集合，从不检查请求。服务器默认绑定回环地址，所以信任边界是*主机*而非*用户*——
> 机器上任何其他进程或本地账号都能访问每个端点，包括向 agent 终端注入按键。对单用户
> 工作站而言这是有意为之，也正因如此才需要本地 token 模式来覆盖其他场景。有几个路由在
> 任何模式下都保持开放，因为它们不携带会话或终端状态：`/health`、API 文档
> （`/docs`、`/redoc`、`/openapi.json`）、OAuth 发现文档、agent 配置 schema 与模板元数据
> 及其校验/预览端点，以及静态的拓扑组件资源。
>
> **客户端。** 无论哪种模式，每个 museloop 客户端都会带上 bearer。`museloop agent` 子命令、
> MCP server 和工作流编排辅助工具会在内部调用时转发 `MUSELOOP_AUTH_LOCAL_TOKEN`；
> `museloop` CLI 自身的 HTTP 调用（`museloop launch`、`museloop session`、`museloop terminal`、
> `museloop workflow`、`museloop info`、`museloop shutdown` 及其背后的轮询）都走
> `utils/api_http.py`，它会把 CLI 环境中的 `MUSELOOP_AUTH_LOCAL_TOKEN` 附加到指向本节点
> `API_BASE_URL` 的请求上，且仅限这些请求；未配置 token 时收到 `401` 会变成一条点名该
> 环境变量的错误。请在运行 `museloop` 的 shell 中导出与服务器启动时相同的
> `MUSELOOP_AUTH_LOCAL_TOKEN`（本地 token 模式），或导出带有该命令所需作用域的 IdP
> 机器 token。内置 Web 界面的 token 来自 URL 片段
> （`http://127.0.0.1:9889/#token=<token>`；该片段会在任何内容渲染之前被移入
> `sessionStorage` 并从地址栏中清除，因此不会作为 URL 的一部分到达服务器），或来自设置页
> 上的 **Server Access Token** 字段；它只保存在那个浏览器标签页中，每次请求以
> `Authorization: Bearer` 发送，终端 WebSocket 握手时以 `?token=` 发送，工作流事件流时以
> `?access_token=` 发送（两个查询参数都会在访问日志中脱敏）。没有设置 token 时，每个
> 客户端发送的内容与之前完全一致。

| 环境变量 | 说明 |
|---------|--------------|
| `MUSELOOP_AUTH_JWKS_URI` | 通用 IdP 的 JWKS 端点（IdP 模式）。 |
| `MUSELOOP_AUTH_AUDIENCE` | 期望的 token 受众（IdP 模式）。 |
| `MUSELOOP_AUTH_ISSUER` | RFC 9728 PRM 端点所通告的签发方（IdP 模式）。 |
| `MUSELOOP_AUTH_LOCAL_TOKEN` | 单独设置时：启用本地 token 模式的共享密钥 bearer。与 IdP 搭配时：museloop 自身客户端在内部调用时转发的机器 JWT。用 `openssl rand -hex 32` 生成；请按写权限凭据对待。 |

<a id="logging-logging"></a>

### 日志（`logging`）

| 配置项 | 默认值 | 说明 |
|---------|---------|--------------|
| `level` | `"INFO"` | museloop server 日志文件的日志级别。 |

## 环境变量参考

### 已通过 ConfigService 接通

下面每个 `MUSELOOP_*` 变量都与某个 `settings.json` 键一一对应，并通过标准优先级链解析——
环境变量胜过文件，而两者在存在显式 CLI 标志的地方都输给该标志。设置环境变量或
`settings.json` 键都会产生真实的运行时效果。

| 环境变量 | 配置路径 | 类型 |
|---|---|---|
| `MUSELOOP_TERMINAL_BACKEND` | `terminal.backend` | str |
| `MUSELOOP_HERDR_SESSION` | `terminal.herdr_session` | str |
| `MUSELOOP_HERDR_AUTO_START` | `terminal.herdr_auto_start` | bool |
| `MUSELOOP_TERMINAL_SPAWN_MODE` | `terminal.spawn_mode` | str |
| `MUSELOOP_TERMINAL_PANE_WINDOW` | `terminal.pane_window` | str |
| `MUSELOOP_TERMINAL_PANE_LAYOUT` | `terminal.pane_layout` | str |
| `MUSELOOP_MCP_APPS_ENABLED` | `apps.enabled` | bool |
| `MUSELOOP_MCP_APPS_STATIC_DIR` | `apps.static_dir` | str |
| `MUSELOOP_LOG_LEVEL` | `logging.level` | str |
| `MUSELOOP_MEMORY_ENABLED` | `memory.enabled` | bool |
| `MUSELOOP_MEMORY_LIFECYCLE_ENABLED` | `memory.lifecycle.enabled` | bool |
| `MUSELOOP_MEMORY_SUPERSEDE_AUTO` | `memory.supersede.auto` | bool |
| `MUSELOOP_MEMORY_RELATIONSHIPS_CONTENT_LINKS` | `memory.relationships.content_links` | bool |
| `MUSELOOP_MEMORY_NON_ACCESSING_INSPECTION` | `memory.non_accessing_inspection` | bool |
| `MUSELOOP_MEMORY_EXPLAIN_ENABLED` | `memory.explain_enabled` | bool |
| `MUSELOOP_MEMORY_COMPILE_MODE` | `memory.compile_mode` | str（`llm`/`append`） |
| `MUSELOOP_MEMORY_FLUSH_THRESHOLD` | `memory.flush_threshold` | float |
| `MUSELOOP_MEMORY_VAULT_ENABLED` | `memory.vault.enabled` | bool（只能用于禁用） |
| `MUSELOOP_MCP_REQUEST_TIMEOUT` | `server.mcp_request_timeout` | int |
| `MUSELOOP_EVENT_BUS_MAX_QUEUE_SIZE` | `server.event_bus_max_queue_size` | int |
| `MUSELOOP_PROVIDER_INIT_TIMEOUT` | `server.provider_init_timeout` | int |
| `MUSELOOP_STARTUP_PROMPT_HANDLER_TIMEOUT` | `server.startup_prompt_handler_timeout` | int |

完整表格位于 `ConfigService.ENV_REGISTRY`（`services/config_service.py`）——这是本文档所镜像的事实来源。

### 仅环境变量（settings.json 中的取值尚未被认可）

它们对应 `network.*` / `auth.*` 的 schema 路径，仅作文档说明；实际只有环境变量被读取——
原因见上文 [Network](#网络network仅环境变量) 和 [Auth](#认证auth仅环境变量)
两节中的说明。

| 环境变量 | 配置路径 | 类型 |
|---|---|---|
| `MUSELOOP_AUTH_JWKS_URI` | `auth.jwks_uri` | str |
| `MUSELOOP_AUTH_AUDIENCE` | `auth.audience` | str |
| `MUSELOOP_AUTH_ISSUER` | `auth.issuer` | str |
| `MUSELOOP_ALLOWED_HOSTS` | `network.allowed_hosts` | 逗号分隔的列表 |
| `MUSELOOP_CORS_ORIGINS` | `network.cors_origins` | 逗号分隔的列表 |
| `MUSELOOP_WS_ALLOWED_CLIENTS` | `network.ws_allowed_clients` | 逗号分隔的列表 |
| `MUSELOOP_WS_ALLOWED_ORIGINS` | `network.ws_allowed_origins` | 逗号分隔的列表 |

### 启动决策

`MUSELOOP_DECISION_MODEL_ROUTE`、`MUSELOOP_DECISION_EFFORT_ROUTE`、`MUSELOOP_DECISION_PROVIDER_ROUTE`、
`MUSELOOP_DECISION_TASK_FEATURES`、`MUSELOOP_DECISION_ON_TIMEOUT_MS` 和
`MUSELOOP_DECISION_CONFIDENCE_THRESHOLD` 由决策设置加载器读取，不经过 `ConfigService`，
并且会覆盖 `settings.json` 中的 `decisions` 块。上述优先级链并不完全适用：
`museloop-server --decision <point>=<state>` 会设置对应的 point-state 变量
（`MUSELOOP_DECISION_MODEL_ROUTE`、`MUSELOOP_DECISION_EFFORT_ROUTE`、
`MUSELOOP_DECISION_PROVIDER_ROUTE` 或 `MUSELOOP_DECISION_TASK_FEATURES`），因此该标志与那个
变量属于同一层，服务器会一直保持启动时的取值直到重启。`decisions.match`（本地模型目录）
没有环境变量覆盖。见 [启动决策](decisions.md#设置) 和
[把辅助工具匹配到模型](decisions.md#把-helper-匹配到模型)。

### 尚未接入 ConfigService

还有不少其他 `MUSELOOP_*` 变量（运行时/进程身份类变量，如 `MUSELOOP_TERMINAL_ID`、
`MUSELOOP_SESSION_NAME`、`MUSELOOP_WORKFLOW_RUN_ID`；provider 调优类变量，如
`MUSELOOP_HERMES_*`、`MUSELOOP_AGENTS_DIR`、`MUSELOOP_API_HOST`/`MUSELOOP_API_PORT`、
`MUSELOOP_PYTE_STATUS`、`MUSELOOP_EAGER_INBOX_DELIVERY`；以及 `MUSELOOP_AUTH_LOCAL_TOKEN`）
仍在各自调用点通过 `os.getenv` 临时读取，多数集中在 `constants.py`、`mcp_server/server.py`、
`security/auth.py` 和 `providers/*` 模块。它们被刻意排除在本次改动之外，以把差异范围
限定在 issue #357 明确指出的两个面（`settings.json` + `config.json`）；把它们并入注册表是
自然的后续工作，但配置统一并不要求这么做。

| 环境变量 | 默认值 | 类型 | 用途 |
|---|---|---|---|
| `MUSELOOP_HOME_DIR` | `~/.aws/museloop` | str（路径） | 所有 museloop 状态的基础目录。见上文 [数据目录](#数据目录museloop_home_dir)。 |
| `MUSELOOP_INSTANCE_LABEL` | *（无）* | str | 该服务器的短名称，例如 `Cluster Mode`。`GET /health` 会以 `instance_label` 报告它，Web 界面会在标题旁和浏览器标签页中显示它，从而可以区分同时打开的两个界面（本地服务器和集群 supervisor）。仅用于展示。`/health` 在任何认证模式下都是开放的，因此能访问服务器的任何人都能读到它：不要放任何私密信息。 |

渲染屏幕的状态检测引入了 `MUSELOOP_PYTE_STATUS`（默认 `true`）和
`MUSELOOP_PYTE_MIDBURST_PROBE_S`（默认 `1.0`，即中途 PROCESSING 探测之间的最小间隔；
见 [事件驱动架构](event-driven-architecture.md#状态监视器servicesstatus_monitorpy-发布者--消费者)），
两者都在 `constants.py` 中读取。管道窗格存活看门狗（issue #388，`services/fifo_reader.py`）
又引入了六个此类临时变量，它们通过 `constants.py` 中的 `_env_int`/`_env_float` 直接读取，
而不经过 `ConfigService`——它们不像上表中的行那样有 `settings.json` 映射：

| 环境变量 | 默认值 | 类型 | 用途 |
|---|---|---|---|
| `MUSELOOP_PIPE_LIVENESS_CHECK_INTERVAL_S` | `4.0` | float | 看门狗比对存活窗格内容与 FIFO 投递情况的频率，按已登记的终端分别计算。 |
| `MUSELOOP_PIPE_LIVENESS_TAIL_LINES` | `80` | int | 每次检查比对的存活窗格内容行数（`capture-pane` 的尾部大小）。 |
| `MUSELOOP_PIPE_LIVENESS_STALL_CHECKS` | `2` | int | 重新武装已停滞的转发器之前，需要连续多少次出现偏差。 |
| `MUSELOOP_PIPE_LIVENESS_MAX_REARM_FAILURES` | `5` | int | 看门狗放弃某个终端之前，连续多少次重新武装失败。 |
| `MUSELOOP_PIPE_LIVENESS_COLD_START_GRACE_S` | `3.0` | float | 终端登记之后的宽限期：在此期间，从未投递过一个字节的 FIFO 会被视为冷启动停滞（harness-control#93），而不是「还在启动中」。 |
| `MUSELOOP_PIPE_LIVENESS_MAX_COLD_START_ATTEMPTS` | `5` | int | 看门狗放弃某个终端之前，连续多少次冷启动重新武装尝试（rearm() 成功但管道仍未投递）——这是与 `MUSELOOP_PIPE_LIVENESS_MAX_REARM_FAILURES` 不同的失败类别和计数器，后者只统计 rearm() 抛错。 |

`museloop fleet` / `museloop worker` 命令（见 [控制平面](control-planes.md#远程机群)）
又引入了两个变量，直接在 `utils/fleet.py` 中读取。它们是这些命令接受的全部配置，而且都
没有默认值：缺少其中任何一个时，每个叶子节点都会以 `No fleet configured.` 退出，而不会
回退到本地服务器。

| 环境变量 | 默认值 | 类型 | 用途 |
|---|---|---|---|
| `MUSELOOP_ELASTIC_BROKER_URL` | *（无）* | str（URL） | 舰队 worker broker 的基础 URL，例如端口转发之后的 `http://127.0.0.1:9890`。 |
| `MUSELOOP_ELASTIC_BROKER_TOKEN` | *（无）* | str | 以 `X-museloop-Broker-Token` 发送的共享密钥。它授权释放 worker 以及向其 agent 发送输入，因此请按写权限凭据对待。 |

## API 端点

| 方法 | 端点 | 说明 |
|--------|----------|-------------|
| `GET` | `/settings/agent-dirs` | 获取当前的 agent 目录（与默认值合并后） |
| `POST` | `/settings/agent-dirs` | 更新 agent 目录 |
| `GET` | `/settings/skill-dirs` | 获取全局 skill 存储路径和额外的 skill 目录 |
| `POST` | `/settings/skill-dirs` | 设置额外的自定义 skill 目录 |
| `GET` | `/settings/memory` | memory 子系统是否启用 |

完整 API 参考见 [api.md](api.md)。

## 从旧的双文件设置迁移

此前，`terminal_backend` / `herdr_session` 存放在独立的 `~/.aws/museloop/config.json` 中，
由 `backends/factory.py` 内联读取。升级后首次读取时，如果 `config.json` 存在且
`settings.json` 中还没有 `terminal` 段落，`ConfigService` 会把 `terminal_backend` →
`terminal.backend`、`herdr_session` → `terminal.herdr_session` 复制进 `settings.json`，
并记录一次迁移日志。`config.json` 会原样留在磁盘上，但之后不再被读取——它已废弃。
