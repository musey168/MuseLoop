# 设计文档：museloop-agent-plugins

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

> **归档议题：** [musey168/museloop#573](https://github.com/musey168/museloop/issues/573) — “【特性】Agent Plugins 1.0 支持 —— 把 museloop 生态打包成可移植插件，并提供插件安装/市场界面”（标签 `enhancement`、`feature`）。
> **冻结为历史记录：** 本文描述的是 #573 设计时仓库的样子，之后并未持续更新。文中凡把 `museloop-contributing` 说成依赖 #448 或尚未存在之处，后续已经改变：#448 已合并，#1121 把该技能加进了 `museloop-contributor` 包。
> **维护者决策：** **M1 已决定 —— 选项 A，Agent 插件使用 `museloop plugin`**
> （记录于[命名与命名空间](#naming-and-namespacing)与
> [决策表](#decisions-requiring-maintainer-sign-off)）。**M2**–**M4** 仍未决定；
> 依赖它们的发布闸门会在相关处点明。决定 M1 满足了需求 16.5 的前置条件，但**并不**在本次
> 变更中开放该界面：`MUSELOOP_AGENT_PLUGINS_ENABLED` 仍然默认关闭，因为翻转开关属于行为变更，
> 应当放到独立可评审的提交里，而不是搭着命名决策一起走。

## 概述

本特性让 museloop 成为 [Agent Plugins 1.0.0](https://agent-plugins.org/specification) 开放规范的参与者，并且站在**契约的两侧**。

**作者侧。** museloop 把**它自己**打包成符合规范的 Agent Plugins —— 一个 `plugin.json` manifest、一棵承载 museloop 编排技能的 `skills/` 目录树，以及（增量 2）**ops** MCP 服务器（`museloop-ops-mcp-server`）的 `mcp.json` 条目。任何兼容 Agent Plugins 的客户端都能安装该包，并在没有 museloop 专用集成代码的情况下驱动一个真实的 museloop 会话。**这些客户端具体是哪些，是客户端自己的声明，不是 museloop 的声明：** museloop 端到端实际验证过的是 Kiro CLI 与 Claude Code，而本文此前把 VS Code、Cursor、Copilot、Codex 说成已经验证（`docs/agent-plugins.md` 里已修正同一类越界表述）。**第二个面向贡献者的包**承载扩展 museloop 自身所需的技能。

**客户端侧。** museloop 通过一条刻意保持纤薄的 **resolve → validate → install → deliver** 流水线*消费* Agent Plugins。插件提供的技能经由 museloop 既有的技能投递机制（`utils/skills.py`、`utils/skill_injection.py`、`services/install_service.py`）投递到每一个 museloop provider，并通过 `museloop plugin` CLI 命令组与 Web UI 的已安装插件面板呈现。

两侧恰好只共享一项资产：用于校验 manifest 的固定版本规范 schema。其余部分彼此独立，这正是让工作可以拆到并行工作流的原因。

## 目标

1. museloop 是 [§11.1](https://agent-plugins.org/specification) 下的**合规客户端** —— 能从目录加载插件、用本地固定的 schema 校验封闭的 `plugin.json`、在固定位置发现组件，并至少支持一种组件类型。
2. museloop 为自身发布**合规的包** —— 一个面向运维者、外部客户端可安装用来驱动 museloop 会话的包，以及一个面向贡献者、用于扩展 museloop 的包 —— 两者都通过同一条流水线完成校验与安装。
3. 插件提供的技能通过各 provider 已经在用的投递机制到达**每一个** museloop provider —— 不新增按 provider 划分的技能通路。
4. 无效插件，或一个总体有效插件内部的无效组件，都会**被跳过并给出报告**，绝不让运行中的会话或其他插件降级。

## 非目标

这些是有意推迟的，不是疏漏。

| 非目标 | 理由 |
|---|---|
| 信任模型、签名、来源验证、权限声明 | 规范本身已在 [`FUTURE_CONSIDERATIONS.md`](https://github.com/agentplugins/agent-plugins-spec/blob/main/FUTURE_CONSIDERATIONS.md) 中推迟。**museloop 继承该推迟，而不是自创一套。** |
| 插件注册表、市场索引，或搜索/发现服务 | 同一推迟。界面就是 resolve → validate → install，别无一物（决策 **D2**）。 |
| 插件之间的依赖解析 | 规范已推迟。v1 中不存在 `dependencies` 字段。 |
| 为插件 MCP 服务器注入密钥 | 规范禁止在 `env`/`headers` 中放置密钥，也未定义可移植的凭据机制。museloop 既有的 `services/secret_gate.py` 与 `museloop env` 仍是唯一通路。 |
| 企业级允许/阻断策略、插件生命周期的审计事件 schema | 规范已推迟。museloop 的 `services/audit_log.py` 可以记录安装，但未定义新的可移植 schema。 |
| 改动、包装或弃用 museloop 既有的**事件插件**系统 | 明确不在范围内（决策 **D7**）。见[命名与命名空间](#naming-and-namespacing)。 |
| 技能与 MCP 服务器之外的组件类型（hooks、agents、commands、LSP） | 在 v1 格式之外（[§7](https://agent-plugins.org/specification)）。museloop 必须忽略它们，而不是解释它们。 |

由于 museloop 在此没有信任模型，安全姿态在[安全考量](#security-considerations)中直白陈述：**安装一个 Agent Plugin 等同于运行来自该来源的不可信代码。**

## 命名与命名空间

> **本节是该特性所有公开界面的前置闸门。** 有四项需要在任何用户可见名称落地前由维护者决策，标记为 **M1**–**M4**。**M1 现已决定（选项 A）。** **M2**–**M4** 仍未决定。

museloop 已经发布了一套无关的**事件插件**系统。它必须保持原封不动：

| 既有产物 | 路径 / 标识符 | 状态 |
|---|---|---|
| 事件插件基类 + 注册表 | `src/museloop/plugins/{base,events,registry}.py`，类 `PluginRegistry` | **未改动** |
| 事件派发 | `src/museloop/services/plugin_dispatch.py` | **未改动** |
| 入口点组 | `museloop.plugins` | **未改动** |
| 内置事件插件 | `src/museloop/plugins/builtin/` | **未改动** |
| 示例事件插件 | `examples/plugins/museloop-discord/` | **未改动** |
| 文档 | `docs/plugins.md` | 仅加消歧义横幅 |
| 编写技能 | `skills/museloop-plugin/`（+ 镜像 `src/museloop/skills/museloop-plugin/`） | 见 **M4** |

### 模块位置（已决定）

新代码放在**同级**包中，而不是既有包之下：

```
src/museloop/agent_plugins/
├── __init__.py          # public surface: load/validate/install/list/remove
├── models.py            # PluginManifest, McpConfig, PluginRecord, findings
├── validation.py        # total validator over a directory
├── containment.py       # plugin-root path containment (§4.1 failure ladder)
├── resolver.py          # PluginSource -> staged local directory
├── installer.py         # stage -> validate -> atomic publish -> project
├── store.py             # installed-set state, install records
├── projection.py        # skill delivery bridge into SKILLS_DIR
├── mcp_mapping.py       # Increment 2: mcp.json -> museloop mcpServers + expansion
└── mcp_delivery.py      # Increment 2: mapped servers -> agent profile mcpServers
```

`agent_plugins/` **不**嵌套在 `plugins/` 之下。嵌套会让 import 处的 `from museloop.plugins import ...` 产生歧义 —— 这是所能获得的价值最高的消歧 —— 并且会暗示新系统从属于事件插件系统，而事实并非如此。

**类型名不得冲突。** `PluginRegistry` 已被事件插件系统占用，并在 `services/terminal_service.py` 与 `api/main.py` 中作为*参数类型*复用。因此新类型回避裸词 “Registry”：`InstalledPluginStore`、`PluginManifest`、`PluginValidationReport`、`PluginRecord`、`PluginSource`。

### CLI 动词冲突（**M1** —— 已决定：选项 A）

`museloop plugin` 目前是空闲的（`cli/main.py` 注册了 `skills`、`profile`、`session` 等，没有 `plugin`）。但 `docs/plugins.md` **公开承诺**把 `museloop plugin list / info / enable / disable / reload` 作为*事件*插件的未来界面。把 `museloop plugin` 给 Agent 插件，就是撤回该承诺。

| 选项 | Agent 插件 | 事件插件 | 评估 |
|---|---|---|---|
| **A（推荐）** | `museloop plugin add\|list\|remove\|validate` | `museloop event-plugin …`（未来），文档承诺改写 | 开放规范里的名词才是用户从其他客户端带过来的词，符合人体工学的名字应该给可移植概念。代价：要修改一处已记录的未来界面。 |
| B | `museloop agent-plugin …` | `museloop plugin …`（未来） | 零撤回，但可移植特性的每份文档/教程都带九字符前缀，且从其他客户端过来的用户会先猜错。 |
| C | `museloop plugin add\|list\|remove` + 事件插件用 `museloop plugin runtime …` | 嵌套 | 一个名词，两种含义 —— 理解成本最差。已否决。 |

**已决定：选项 A** —— `museloop plugin add|list|remove|validate` 命名可移植的 Agent
Plugins 概念，`docs/plugins.md` 中的事件插件路线图界面相应改写（该改写就是本 PR 对该文件
+14/−4 的 diff）。议题作者 @plauzy 于 2026-09-18 签字同意。

这里接受的撤回是真实的，值得直白说明：`docs/plugins.md` 曾公开承诺为*事件*插件提供
`museloop plugin list / info / enable / disable / reload`，该承诺被撤回。事件插件在此界面
建成时（若有）使用 `museloop event-plugin …`。理由就是上面选项 A 给出的理由 —— 开放规范
里的名词才是用户从其他客户端带过来的词，所以符合人体工学的名字应归可移植概念，而不是归
museloop 的内部观察者系统。

**该决策并不开放界面。** 需求 16.5 禁止在 *M1 未决期间*发布管理界面；关闭 M1 解除了该禁令，
但本身并不构成“发布”的决定。本次变更中 `MUSELOOP_AGENT_PLUGINS_ENABLED` 仍然默认关闭。
翻转它是行为变更，有自己的评审面 —— 当前所有闸门测试都断言关闭状态 —— 应放在独立提交里。

#### 需求 16.5 的发布闸门如何执行

16.5 规定在 M1 未决期间，管理界面 SHALL NOT 发布给最终用户。本设计早期版本将其读作“可达但不宣传” —— Click 的 `hidden=True`、TUI 行上的 `Policy::Hidden`、以及默认关闭的 Web 标签页。第 2 版评审正确地否决了其中一半：隐藏导航不是执行闸门。`hidden=True` 只是抑制帮助文本，派发不受影响；而 HTTP 路由当时是无条件装饰器，唯一依赖是鉴权检查，而鉴权关闭时该检查是空操作。

现在的闸门是执行闸门，仿照 AG-UI 先例（`MUSELOOP_AGUI_ENABLED` → 404，`api/main.py`）：

| 界面 | 机制 |
|---|---|
| CLI | 闸门未开时命令组回调直接抛出异常；`hidden=True` 保留，但现在是装饰性的，不再承重 |
| HTTP | 四个路由的第一条语句都调用 `_require_plugins_enabled()`，并以 `agent plugin surface disabled` 返回 404 |
| TUI | `Policy::Hidden` 行被从 `commands()` 中过滤掉 —— 本就不可执行，未变 |
| Web | `PLUGINS_TAB_ENABLED = false` 是构建期常量 —— 本就是真正的关闭开关，未变 |

单一谓词 `agent_plugins.gate.agent_plugins_surface_enabled()` 读取 `MUSELOOP_AGENT_PLUGINS_ENABLED`（默认关闭，`1`/`true`/`yes`），使 CLI 与 API 不可能对“界面是否生效”产生分歧。它按设计只读环境变量：这是发布闸门，不是用户偏好，而 `settings.json` 开关会诱使运维者把选择持久化到一个公开命名尚未确定的界面上。该闸门对动词或路由路径不持意见 —— 解决 M1 会翻转默认值并移除守卫，那是另一次变更。

### 扩展命名空间（**M2** —— 阻塞）

[§8](https://agent-plugins.org/specification) 要求客户端专属 manifest 数据放在反向域名命名空间下，客户端专属文件放在恰好同名的顶层目录下。一旦第三方插件发布 `extensions: { "<museloop-namespace>": {...} }`，该字符串就是**永久的公开 API** —— §8 说客户端 “SHOULD keep the namespace stable”。

候选：`com.amazonaws.museloop`、`io.github.musey168.museloop`、`io.github.musey168.museloop`。

增量 1 **完全不实现扩展命名空间** —— museloop 不读取任何 `extensions` 成员、不读取扩展目录，并按 §8.1 忽略每个命名空间且不校验其内容。这完全合规，并在不阻塞交付的前提下推迟 M2。在 museloop 读取或记录*任何*扩展数据之前，必须解决 M2。

### 文档术语（**M3**）

- `docs/plugins.md` 保留路径（入站链接、`scripts/validate_markdown_links.py`），H1 改为 **“Event Plugins”**，并加一条与 Agent 插件区分的横幅。拒绝重命名文件：断外部链接，而横幅已能提供同样的理解收益。
- 新增 `docs/agent-plugins.md` 覆盖可移植特性。除不可信内容警告外，必须声明：**`uv`** 前置条件、**`museloop-server` 运行于 `http://127.0.0.1:9889`** 的前置条件、**仅本机（localhost-only）** 姿态，以及两包拆分（运维者要哪个包 vs. 贡献者要哪个包）。见[包的前置条件](#package-prerequisites-stated-in-the-manifest-and-the-docs)。
- `docs/skills.md` 增加一节讲插件提供的技能，并指向投射行为。
- 全仓库术语规则，由评审执行：**“event plugin”** 与 **“agent plugin”** 永远带限定词；裸的 “plugin” 只允许出现在标题已限定范围的文档内。

### `museloop-plugin` 技能（**M4**）

`skills/museloop-plugin/SKILL.md` 描述如何编写*事件*插件，其 `description` —— “add a plugin that reacts to museloop lifecycle or messaging events” —— 现在会与 Agent 插件请求争夺激活。需要两处改动：

1. 重命名为 `museloop-event-plugin`，同步更新 `scripts/sync_skills.py` 中的 `SHIPPED_SKILLS` 白名单与包内镜像。
2. **重命名已发布技能目前不可迁移。** `cli/commands/init.py` 中的 `seed_default_skills()` 会跳过已存在的目标，且从不删除，所以升级后的安装会同时留下陈旧的 `museloop-plugin/` 目录与新的 `museloop-event-plugin/` —— 每个 agent 的技能目录里出现两个描述几乎相同的技能。因此重命名需要在 seed 中加一次性退役步骤（未修改则删除，或记录重命名映射）。

新的 `museloop-agent-plugin` 编写技能在此**不在范围内**；生态的 `migrate-agent-plugin` 技能已覆盖编写，museloop 会 dogfood 它（**D4**）。

## 增量边界

[§11.2](https://agent-plugins.org/specification) 确立“只支持技能的客户端也是合规的”。决策 **D3** 照字面执行，边界是一条硬线，不是偏好：

```mermaid
graph LR
    subgraph I1["Increment 1 — skills only (conformant on its own)"]
        A1[constants + store layout]
        A2[pinned schemas + CI drift guard]
        A3[validator]
        A4[resolver]
        A5[installer + projection]
        A6[museloop plugin CLI]
        A7[API + web panel]
        A8[museloop-as-plugin package]
    end
    subgraph I2["Increment 2 — MCP servers"]
        B1[mcp.json schema validation]
        B2[PLUGIN_ROOT / PLUGIN_DATA expansion]
        B3[per-provider MCP mapping]
        B4[transport capability matrix]
        B5[mcp.json in museloop's own package]
    end
    I1 --> I2
```

**增量 1 必须在完全不含 `mcp.json` 支持的情况下可发布且合规。** 具体地，以下内容仅属增量 2，不得出现在增量 1 代码中：`mcp_mapping.py`、任何对 `${PLUGIN_ROOT}`/`${PLUGIN_DATA}` 的引用、任何代插件启动的子进程，以及 `mcp.schema.json` 校验路径。增量 1 检测到 `mcp.json` 时，记录 `mcp_present: true` 并给出 “MCP not supported in this museloop version” 发现项，然后继续 —— 这正是 [§11.3](https://agent-plugins.org/specification) 规则 1 与 §7.2.2 规则 4 对不支持的组件类型所规定的。

边界的可观测测试：**增量 1 的测试套件中不包含任何启动插件子进程的测试**，且 museloop 自己的包在增量 2 之前不发布 `mcp.json`。

该边界有一个不容错过的后果：**增量 1 合规且可发布，但它不能关闭 #573。** 因为 museloop 的包在增量 1 中不发布 `mcp.json`，要求 `museloop-ops` 工具在 ≥2 个客户端中可调用的验收标准在那里无法满足 —— 见[覆盖图中的 AC2](#coverage-of-573s-acceptance-criteria)。守住边界与关闭议题是两件不同的事。

## 架构

```mermaid
graph TD
    subgraph Sources
        S1[local directory]
        S2[git repo @ ref]
    end

    S1 --> R[resolver.py<br/>PluginSource → staging dir]
    S2 --> R

    R --> V[validation.py<br/>total validator]
    P[(pinned schemas<br/>schemas/agent_plugins/1.0.0/)] -.->|"read from disk<br/>NEVER fetched (§5.2)"| V
    V --> C[containment.py<br/>§4.1 failure ladder]

    V --> I[installer.py<br/>atomic publish]
    I --> ST[(AGENT_PLUGINS_DIR<br/>PLUGIN_ROOT per plugin)]
    I --> SR[(install records<br/>.state/*.json)]
    I --> PD[(AGENT_PLUGIN_DATA_DIR<br/>PLUGIN_DATA, survives updates)]

    I --> PJ[projection.py]
    PJ --> SK[(SKILLS_DIR<br/>existing global skill store)]

    SK --> D1["utils/skills.py<br/>list_skills / build_skill_catalog"]
    SK --> D2["install_service.py<br/>Kiro skill:// glob"]
    SK --> D3["utils/opencode_config.py<br/>skills symlink"]
    D1 --> PR1[Claude Code / Codex / Kimi / Antigravity<br/>runtime catalog]
    D1 --> PR2["Copilot<br/>skill_injection.compose_agent_prompt"]
    D1 --> PR3["load_skill MCP tool"]
    D2 --> PR4[Kiro CLI native progressive loading]
    D3 --> PR5[OpenCode native skill tool]

    ST --> CLI[museloop plugin add/list/remove/validate]
    SR --> CLI
    ST --> API["api/main.py /plugins/*"]
    API --> WEB[web/src/components/PluginsPanel.tsx]

    EV["plugins/ — event plugins<br/>PluginRegistry, museloop.plugins"]
    EV -.->|"NO edge — untouched (D7)"| ST
```

最具影响的架构选择是右侧那条从虚线到实线的路径：**插件技能被投射进既有的 `SKILLS_DIR`，而不是新开投递通路。** 该选择在[技能投递](#7-skill-delivery-the-critical-seam)中论证。

## 组件与接口

### 1. 存储与路径

**目的**：掌管磁盘布局，包括 [§9.1](https://agent-plugins.org/specification) 对 `PLUGIN_DATA` 的保证。

`src/museloop/constants.py` 中新增常量，沿用既有的 `MUSELOOP_HOME_DIR` 派生方式与 `TERMINAL_LOG_DIR` / `FIFO_DIR` 使用的 `0o700` 惯例：

```python
# Installed Agent Plugins. Each child directory is one plugin's PLUGIN_ROOT.
AGENT_PLUGINS_DIR = MUSELOOP_HOME_DIR / "agent-plugins"

# Per-plugin PLUGIN_DATA (§9.1). Deliberately OUTSIDE AGENT_PLUGINS_DIR so an
# update that replaces package bytes cannot destroy persistent plugin state —
# §9.1 requires contents be preserved across plugin updates.
AGENT_PLUGIN_DATA_DIR = MUSELOOP_HOME_DIR / "agent-plugin-data"
```

布局：

```text
~/.aws/museloop/
├── agent-plugins/
│   ├── <plugin-name>/              # PLUGIN_ROOT — exact package bytes, never mutated by museloop
│   └── .state/<plugin-name>.json   # install record (museloop-owned, never inside a PLUGIN_ROOT)
├── agent-plugin-data/<plugin-name>/ # PLUGIN_DATA — created before any subprocess, survives updates
└── skills/                          # existing SKILLS_DIR — projection target
```

`.state/` 是点号前缀的同级项，因此绝不会被误认为插件：`list_installed()` 跳过以 `.` 开头的名字，与 `seed_default_skills()` 在 `SKILLS_DIR` 内以 `.<name>.` 临时目录暂存的既有惯例一致。

**接口**：

```python
class InstalledPluginStore:
    def list_installed(self) -> list[PluginRecord]: ...
    def get(self, name: str) -> PluginRecord | None: ...
    def plugin_root(self, name: str) -> Path: ...
    def plugin_data_dir(self, name: str, *, create: bool = False) -> Path: ...
    def publish(self, staged: Path, record: PluginRecord, *, force: bool) -> PluginRecord: ...
    def unpublish(self, name: str, *, purge_data: bool) -> None: ...
```

`publish()` 使用 `seed_default_skills()` 中已验证的**先暂存后重命名**模式（`TemporaryDirectory(prefix=".<name>.", dir=...)` + `Path.rename`），并复用其 `errno.EEXIST/ENOTEMPTY` 处理。这正是安装原子性的来源，也是正确性属性 **P4**（隔离）背后的机制。

`unpublish(purge_data=False)` 是默认行为：§9.1 说客户端*可以*在卸载时删除 `PLUGIN_DATA`。默认保留使其 `remove` 非破坏性；`museloop plugin remove --purge-data` 显式选择清除。这让幂等性属性（**P5**）精确而非含糊。

### 2. 校验器

**目的**：对任意目录判定它是否是可按加载的插件、其组件是什么 —— **且绝不抛异常**。

```python
def validate_plugin(root: Path) -> PluginValidationReport: ...
```

**职责**：

- 根据声明中的 `$schema` 值选择校验规则。可识别的规范标识符选用本地固定的规则；无法识别的**拒绝该插件**并报告不支持的版本（[§5.2](https://agent-plugins.org/specification)）。**绝不进行任何网络 I/O** —— §5.2 禁止在加载时获取 schema。
- 执行**封闭** manifest 校验，只有恰好两个非致命例外（§5.2、§8.1）：未知顶层字段，以及非对象的 `extensions`。两者都报告并忽略；插件仍加载。其余一律致命。
- 执行 §5.5 名称约束（长度 1–64、`[a-z0-9.-]`、首尾为字母数字、不得含 `--` 或 `..`）。
- 仅在固定位置发现组件（§6.1）：`skills/` 与 `mcp.json`。位置缺失不算错误（§6.2）；位置存在但文件系统类型错误只让**该组件类型**失效。
- 把技能发现为 `skills/` 的**直接子目录**且包含常规 `SKILL.md` —— 不递归下降（§7.1）。每个技能独立校验；无效技能被跳过并报告。
- 通过 `containment.py` 落实 §4.1 的包含阶梯（containment ladder）。

**为什么报告是返回值而不是异常**：CLI、API、Web 面板、安装器与 CI 都需要*同一份*结构化答案，其中五者之三必须渲染部分成功。返回报告的全函数是唯一能服务全部五者的形状。这是正确性属性 **P1**。

校验使用 `jsonschema`（已是运行时依赖，`jsonschema>=4.25`）针对**随包内置（vendored）** 的 schema 文件。

### 3. Schema 固定

**目的**：以可验证的固定满足 §5.2 的“MUST NOT retrieve a schema while loading”。

museloop 在 `scripts/vendor_ext_apps_skills.py` 中已有完全相同的模式：提交到仓库的 `PINNED_REF`/`PINNED_SHA` 常量、刷新模式、退出码非零的 `--check` 漂移模式，以及接入 CI/pre-commit 的 `make` 目标。新组件照搬：

```text
src/museloop/schemas/agent_plugins/1.0.0/
├── plugin.schema.json     # byte-identical to the canonical published schema
├── mcp.schema.json        # Increment 2 (committed in Increment 1, unused)
└── PIN.json               # source URL, ref, sha256 of each file
scripts/vendor_agent_plugins_schemas.py     # refresh + --check
Makefile: refresh-agent-plugins-schemas / check-agent-plugins-schemas
```

把它们放在既有的 `src/museloop/schemas/` 包下（该包已存放 `agent_profile.schema.json`），意味着它们通过既有的 `[tool.hatch.build.targets.wheel] packages` 条目随 wheel 发布，无需改动打包配置。

校验器用 `importlib.resources` 解析 schema，仿照 `seed_default_skills()` 读取随包技能的方式。**必须配置一个拒绝一切远程获取的 `jsonschema` registry/resolver**，使意外的 `$ref` 无法静默变成网络调用 —— 这由正确性属性 **P11** 直接断言。

### 4. 解析器

**目的**：把用户提供的来源变成暂存目录，别无其他。

```python
@dataclass(frozen=True)
class PluginSource:
    kind: Literal["path", "git"]
    location: str
    ref: str | None = None          # git only

def resolve(source: PluginSource, dest: Path) -> ResolvedSource: ...
```

两种来源，都很纤薄（**D2**）：

- `path` —— 本地目录，**复制**进暂存区。复制（而非原地引用）是“发布前先校验”有意义的前提，也让运行中的插件不会在会话运行期间改变。
- `git` —— `git clone --depth 1 [--branch <ref>]` 到暂存区，并在安装记录中记下解析出的提交 SHA。仓库内的子目录可寻址，因为现实中的插件就住在 monorepo 子目录里（museloop 自己的包也会如此）。解析器 SHALL NOT 为 `git` 来源初始化或获取 git 子模块 —— 这是一条明示的非行为，而非 `--depth 1` 当前默认值的副产物，因为未来某个 flag 变化或 git 版本默认值变动，可能悄悄把子模块内容拉进暂存区，从而还得让它穿过包含性校验。

不针对索引做名称解析、不做版本求解、不做签名检查、不做更新检查服务。manifest 中的 `version` 只记录用于展示与陈旧性比较 —— 这是 [§10.2](https://agent-plugins.org/specification) 认可的唯一用途。

### 5. 包含性校验

**目的**：精确实现 §4.1，包括其**最窄适用失败边界**阶梯 —— 这是正确性要求而非实现细节，因为它决定一个错误路径是杀死整个插件还是只杀死一个组件。

```python
def resolve_within_root(root: Path, candidate: Path | str) -> Path | None:
    """Realpath-canonicalize *candidate* and return it only if contained in *root*."""
```

museloop 已有 `utils/path_validation.py::safe_join_under_base`，它做 realpath 规范化并施加显式的包含守卫。该 helper 校验的是*路径分量*，对 §4.1 的情形（以 `./` 为根的配置值，以及遍历发现的符号链接 `SKILL.md`）形状不对。因此 `containment.py` 以同样“先 realpath 再守卫”的技术新增同级函数 `resolve_within_root`，让 CodeQL 污点模型与安全评审姿态原样延续。

阶梯，按 §4.1：

| 失败路径 | 边界 |
|---|---|
| `plugin.json` 在根之外 | 拒绝该插件 |
| 固定组件位置在根之外 | 该组件**类型**无效（§6.2） |
| 发现的 `SKILL.md` 在根之外 | 该**技能**被跳过（§7.1） |
| MCP `command` / `cwd` 未通过包含校验 | 该**服务器条目**无效（§7.2.2）—— 增量 2 |
| 其他任何包内路径 | 拒绝访问该路径 |

§4.1 明确允许目标解析*落在*根内的符号链接，并要求拒绝逃逸的链接 —— 所以解析必须基于 realpath，而非词法。这是正确性属性 **P3**。

### 6. 安装器

**目的**：编排 resolve → validate → publish → project，使任一步骤失败都不改变已安装集合。

```python
def install(source: PluginSource, *, force: bool = False,
            dry_run: bool = False) -> InstallOutcome: ...
def uninstall(name: str, *, purge_data: bool = False) -> UninstallOutcome: ...
```

顺序是承重的：

1. 解析到暂存区。
2. 校验**暂存副本**。若不可加载 → 返回报告，不发布任何东西。
3. 名称冲突时拒绝，除非 `force`（与 `cli/commands/skills.py` 中 `_install_skill_folder` 的 `FileExistsError` + `--force` 语义一致）。
4. 原子发布（暂存 → 重命名）。
5. 重建投射（见下）。
6. 通过调用**既有的** `utils/skill_injection.refresh_all_museloop_managed_agents()` 刷新烘焙进 provider 的产物，正如 `cli/commands/skills.py::_refresh_installed_agents()` 在 `museloop skills add/remove` 后所做。跳过这步会让 Copilot 的 `.agent.md` 目录陈旧 —— 那是唯一在安装时烘焙而非启动时读取的投递路径。
7. 写入安装记录。

`dry_run` 执行 1–2 并返回报告。CI 与作者侧 dogfooding 用它，它也就是 `museloop plugin validate`。

#### 会话运行中时的移除

移除与安装并不对称，因为**有两个 provider 会在会话中途从磁盘读取 `SKILL.md`**：Kiro CLI 解析由 `services/install_service.py` 写入、以 `SKILLS_DIR` 为根的 `skill://` glob；OpenCode 通过 `utils/opencode_config.py::ensure_skills_symlink` 的 `OPENCODE_CONFIG_DIR/skills` 符号链接读取。两者都不在启动时对内容做快照。因此取消发布插件根并清扫其投射，可能从一个*正在*执行任务、即将加载该技能的 agent 脚下抽掉技能 —— agent 会看到破损引用，而不是干净的“该技能已消失”。

随之而来两条要求：

1. **当某个活会话的 profile 引用了该插件投射的技能时，`museloop plugin remove` 必须警告。** 该检查读取运行中终端的 profile（与 `museloop session` 和 `api/main.py` 已暴露的会话/终端状态相同），并把其引用的技能名与安装记录中的 `projected_skill_names` 求交。交集非空时，命令报告受影响的是哪些会话、哪些技能，并要求确认（`--yes` 跳过，供脚本使用）。它**警告**；不拒绝执行 —— 运维者可能确实想要移除插件，而因任何活会话而阻塞移除，会让存储在长会话运行期间无法清理。
2. **悬空链接清扫必须对启动安全。** 清扫在下次投射重建和 `museloop plugin list` 时运行，两者都可能与 `terminal_service.create_terminal` 并发。因此悬空投射链接绝不能向终端创建抛异常：清扫尽力 unlink 并记录日志，读取路径本就容忍它 —— `utils/skills.py::list_skills` 以 `item.is_dir()` 与 `(item / "SKILL.md").is_file()` 为门，而目标消失的符号链接对两者都是 `False`（不是异常），所以断链只是不被枚举。要求是清扫本身也使用投递路径同样的 never-raise 纪律，包括对无法移除的链接（权限、Windows 复制模式目录）。

Kiro 与 OpenCode 仍会看到一个任何设计都无法消除的*瞬时*效应：持有陈旧 glob 结果的 agent 可能尝试一次如今失败的加载。这是警告级别、已报告的结果，不是正确性违规，它正要求 (1) 的确认提示存在的原因 —— 让运维者知晓。

### 7. 技能投递（关键接缝）

**这是本特性风险最高的设计决策；之所以连同其备选方案一起写在这里，是因为它最可能被重新审视。**

museloop 通过**三**套独立机制投递技能，其中只有一套走 `list_skills()`：

| 机制 | 代码 | Provider | 读取自 |
|---|---|---|---|
| 运行时目录 | `utils/skills.py::build_skill_catalog`，在 `services/terminal_service.py:378` 为 `RUNTIME_SKILL_PROMPT_PROVIDERS` 调用 | Claude Code、Codex、Kimi、Antigravity | `list_skills()` → `_skill_search_dirs()` |
| 烘焙目录 | 安装时 `utils/skill_injection.py::compose_agent_prompt` | Copilot | `list_skills()` |
| 原生、直接走文件系统 | `services/install_service.py` 的 `skill://{SKILLS_DIR}/**/SKILL.md` 与 `skill://{SKILLS_DIR}/*/SKILL.md`；`utils/opencode_config.py::ensure_skills_symlink` | Kiro CLI、OpenCode | **字面上的 `SKILLS_DIR` 路径** |
| 按需获取 | `mcp_server/server.py::load_skill` → `load_skill_content` | 所有基于目录的 provider | `_resolve_skill()` |

显而易见的做法 —— 把插件技能根追加到 `_skill_search_dirs()`，与 `get_extra_skill_dirs()` 并列 —— 只用一处函数改动就覆盖了第 1、2、4 行，但**无法**覆盖第 3 行。Kiro 只接收以 `SKILLS_DIR` 为根的 `skill://` glob，而 OpenCode 的 `skills` 条目是指向 `SKILLS_DIR` 的单一符号链接。存放在别处的插件技能对两者都不可见。

> **对本设计的偏离，是刻意实现的：`install_service` 会再发一条 Kiro glob。** 本设计在其他方面把 provider 投递路径视为冻结，而这是唯一被改动的地方。第 3 行原本的单条模式是 `skill://{SKILLS_DIR}/**/SKILL.md`。Kiro 自己展开它，所以它找到哪些文件取决于*它的* glob 实现 —— 而 `**` 对目录符号链接没有唯一共识：Python 自己的 `glob.glob(recursive=True)` 会下降到其中，而 `pathlib.Path.glob` 不会（已验证：符号链接的技能目录在前者下产生匹配，在后者下没有）。由于投射正是把插件技能物化为*目录符号链接*，更严格的解读会让每个插件技能只对 Kiro 隐没，而其他六个 provider 都能看到 —— 这正是属性 10 要排除的失败，且任何 museloop 侧测试都检测不到，因为没有 museloop 代码遍历那条 glob。
>
> 单层的 `*/SKILL.md` 免疫于此：它把符号链接当作目录条目命名并穿透解析，没有可选择的递归下降。它也恰好匹配 museloop 保证的布局，因为技能是存储的直接子项。保留 `**/SKILL.md` 是因为 Kiro 原生支持嵌套技能目录，而 museloop 的目录不支持，撤回它会静默收窄一项既有能力。对 museloop 管理的技能，两种模式解析到相同路径，Kiro 按路径去重。由 `test/agent_plugins/test_delivery_providers.py` 中的 `TestKiroFilesystemGlob` 断言，其中包含一个 `pathlib` 一旦开始跟随这些符号链接就会*失败*的测试 —— 因此该前提是被重新检验的，而不是假定的。

**选定的设计 —— 投射。** `projection.py` 把每个有效插件技能物化为 **`SKILLS_DIR` 内的受管符号链接**：

```text
SKILLS_DIR/<skill-name>  ->  AGENT_PLUGINS_DIR/<plugin-name>/skills/<skill-name>
```

后果：

- **零 provider 改动。** Kiro 既有的 glob、OpenCode 既有的符号链接、`list_skills()`、`build_skill_catalog()`、`compose_agent_prompt()` 与 `load_skill` 全部原样工作。所有已测试的投递路径都被继承，包括 Kiro 的原生渐进式加载与 OpenCode 的原生技能工具。
- **名称相等性得以保持。** 文件夹名与 frontmatter `name` 不一致时 `utils/skills.py::_load_skill_folder` 会抛错，Agent Skills 规范也要求一致。因此链接以*不带前缀*的技能名命名 —— 不加命名空间前缀就无法重写插件字节，而 §4.1 的“museloop 永不改动 PLUGIN_ROOT”姿态禁止那样做。
- **`Path.is_dir()` 会跟随符号链接**，所以 `list_skills()` 的 `item.is_dir()` 与 `(item / "SKILL.md").is_file()` 检查可穿过链接成功，无需改动。
- **冲突被拒绝，绝不静默解决。** 若 `SKILLS_DIR/<skill-name>` 已作为内置或用户添加的技能存在，则跳过投射并发出发现项。先存在的技能继续解析。这既符合 `_install_skill_folder` 的“除非 `--force` 否则拒绝”，也符合 `ensure_skills_symlink` 的明确姿态：绝不在自己并不拥有的路径上修复用户拥有的状态。这是正确性属性 **P8**。
- **插件与插件之间的冲突需要确定性的赢家，且不能是“谁先到”**。先存在者胜解决了插件 vs. *非插件*。当两个已安装**插件**都提供名为 `<name>` 的技能时，从对方角度看都不算“先存在”，而投射是从头重建的派生状态 —— 所以若无显式规则，赢家就取决于存储恰好被迭代的顺序，并且可能在未变安装集的两次重建之间翻转。规则：
  
  > 在提供同名技能的插件之间，赢家是**插件名字典序最小**（按 manifest `name` 的字节序，§5.5 已将其约束为 `[a-z0-9.-]`）的那个。每个落败者都被跳过，并给出点名获胜插件的 `SKIPPED` 发现项。
  
  插件 `name` 在已安装集合中唯一（除非 `--force`，安装拒绝名称冲突；`--force` 是替换而非共存），并持久化在 `.state/<name>.json` 的安装记录中，因此该规则是对持久状态的全序 —— 绝不依赖目录迭代顺序、`os.scandir` 结果或 `mtime`。
  
  **刻意不用 `installed_at` 作为排序键**，尽管它也被持久化：它编码的是安装*顺序*，所以先装 A 再装 B 与先装 B 再装 A 会从同一最终安装集选出不同赢家，而同秒安装会在时间戳上打平、终究退回迭代顺序。按 `name` 排序使投射成为“*哪些*插件已安装”的纯函数，与“它们*如何*装进去”无关。
  
  **接受的后果：** 安装一个字典序更小的插件，可能在下次重建时把既有投射从名称靠后的插件那里重新指派过来。这是可见的（两侧各有发现项，且 `museloop plugin list` 显示来源）且确定的，严格优于依赖不可见历史的赢家。由 **P8** 断言。
  
  **赢家重新指派本身是可观测事件，而不只是落败者上的 `SKIPPED` 发现项。** 需求 13.3（投射是已安装集合的纯函数）加上上述字典序规则意味着：安装新插件可能在紧接着的下一次重建中，把某个*既有、已投射*技能名冲突的赢家静默改为新插件 —— 一个原本可用的技能改变了来源，除对落败插件的 `SKIPPED` 发现项外毫无信号。对一种改变 agent 现在收到哪份插件内容的转变而言，那信号不够。因此投射重建还有这条额外、明确的要求：
  
  > 当投射重建改变了某个技能名的获胜插件、而该技能名此前已在另一个赢家下投射过时，THE Projection_Engine SHALL 发出一个 `WARNING` 级别发现项，点名先前赢家与新赢家，此外还要有已要求给落败插件的 `SKIPPED` 发现项。
- **投射是派生状态**，在每次 add/remove/update 时从已安装集合幂等重建，并清扫悬空链接。它从不是真相来源。

接受的代价，如实陈述：

- Windows 上创建符号链接需要开发者模式或提权。**复制模式回退**（`settings.json` 中的 `skills.projection_mode: "symlink" | "copy"`，与既有的 `skills.extra_dirs` 并列）覆盖该情况；复制模式在每次投射重建时重新复制，正确但不免费。
  
  **决策（评审 3）：复制的投射自带来源凭据。** 指向插件存储的符号链接*在结构上*属于 museloop，投射引擎依赖这一点；复制的目录没有该性质，所以此前从投射*模式*推断所有权（“在复制模式下，目录就是我们放置的形状”），对常规文件则完全没有依据（`if path.is_file(): return True` —— “零散文件可以按名删除”）。两者都是披着结构外衣的名称主张，评审对后果说得很直白：对某个名称的先前主张无法证明*当前字节*属于 museloop。具体地，把某个投射技能替换为同名常规文件后卸载插件会把该文件 unlink，而就地编辑复制的技能会在下次重建时被覆盖。现在每个复制的投射都带有 `.museloop-projection.json` —— `{format, plugin, skill, source, digest}`，其中 `sha256-tree-v1` 摘要覆盖被复制的树（排序的相对路径、条目类型、大小、字节；`followlinks=False`；标记自身排除，否则该值永远无法校验）。于是所有权恰好是三种：解析到存储内部的符号链接；标记校验通过（格式正确、`source` 在存储内、摘要仍相等）的目录；或 —— **认领规则** —— 与调用方指称的源逐字节相同的无标记目录，这使无标记时代的副本可管理，而不是永远被搁置。常规文件（或套接字、设备）永远不是我们的。`plugin`/`skill` 是诊断信息，刻意*不*与调用方的预期匹配，因为合法的赢家转换会把一个名称从一个插件交给另一个。已否决：存储侧的摘要记录（会重新扩大 `store.update_projected_names` 为关闭而加入的并发面，且 `release_projected_name` 还得清理它）；`(st_dev, st_ino)` 身份（ext4 会立刻复用 inode 号）；不带摘要的标记（就地编辑仍会被清扫，即发现项未修）。同一谓词现在也管 `_materialize` 与 `_sweep`，这也解决了二者之间的矛盾：清扫此前拒绝指向存储外的符号链接，而 `_materialize` 会替换它，因为其守卫问的是“这是不是一个未被认领的*目录*”。代价：复制的树在重建时会被哈希，按重建记忆化并跨选举与物化使用，且刻意*不*复用于清扫（物化刚重写过其中一些树）。所有残留都偏向过度保留 —— 未经证明的目录被保留并报告，绝不删除。`museloop skills add` 复制时使用 `ignore=ignore_patterns(MARKER_FILENAME)`，所以用户从投射副本自建的技能无法继承一个仍能校验、从而可被清扫的标记。
- 来源在技能文件夹名中不可见。可通过读取安装记录恢复：每条记录的 `projected_skill_names` 精确记下该插件投射了什么，`museloop plugin list` 也会显示。**评审 4 修正：** 曾有一个 `agent_plugins/provenance.py` 模块包装该查询，其 docstring 点名 `museloop plugin list`、Web 面板与 `museloop skills list` 为消费方 —— 但它们都没 import 它。评审 5074181308 认定它是死生产代码；已删除，而曾以它为唯一 importer 的两个测试模块现在各自带一个本地 oracle，这也正是测试 oracle 的正确形状（与被测代码共享实现的 oracle 无法发现该实现中的 bug）。`SkillMetadata` **不**扩展 —— 它建模的是 `SKILL.md` frontmatter，而投射不是 frontmatter。

已否决的备选：**多根**（为 Kiro 每个插件发一条 `skill://` glob，把 OpenCode 的 `skills` 符号链接改造成符号链接目录）—— 需要改两条 provider 路径，并把用户拥有的符号链接转成 museloop 管理的目录，而 `ensure_skills_symlink()` 明确拒绝那样做。**仅注册额外目录** —— 会让 Kiro 与 OpenCode（包括 museloop 的默认 provider）拿不到插件技能。

### 8. CLI

新命令组位于 `src/museloop/cli/commands/agent_plugin.py`，在 `cli/main.py` 注册，结构上是 `cli/commands/skills.py` 的直接同级（同样的 `click.group()` 形状、同样的 `raise click.ClickException(str(exc))` 错误约定、同样的变更后刷新调用）：

```text
museloop plugin add <source> [--ref REF] [--subdir PATH] [--force] [--dry-run]
museloop plugin list [--json]
museloop plugin remove <name> [--purge-data]
museloop plugin validate <path>          # report only, installs nothing
```

`list` 与 `validate` 支持 `--json`，因为舰队的 `check-goal.sh` 谓词与 CI 需要机器可读报告；人类输出是表格，沿用 `museloop skills list` 的两列风格。

### 9. HTTP API 与 Web 面板

`api/main.py` 是扁平的（没有 routers 包），因此端点在既有的 `/skills/{name}` 与 `/settings/skill-dirs` 处理器旁内联添加：

| 方法 | 路径 | 用途 |
|---|---|---|
| `GET` | `/plugins` | 已安装集合 + 每插件发现项 + 占用的技能名 |
| `POST` | `/plugins` | 从某来源安装 |
| `POST` | `/plugins/validate` | 只校验不安装 |
| `DELETE` | `/plugins/{name}` | 卸载 |

Web：`web/src/components/PluginsPanel.tsx`，加上 `api.ts` 的一处新增与 `App.tsx` 的新标签页。该标签页**追加在标签数组最后** —— `App.tsx` 有一条明确注释说 Memory 是最后追加的，“以便既有标签页的 Alt+N 编号永不位移”，该约束被继承。面板渲染已安装集合、每个插件的发现项（包括非致命项），以及每个插件贡献的技能。

**Web_Panel 是 warn-and-confirm 行为的第二个独立执行点，而不是 API 报告的被动展示。** 需求 15 把 warn-and-confirm 闸门放在 CLI 上；需求 17.5 只要求 `GET`/`DELETE` 响应*报告*受影响的会话与技能 —— 它本身不要求任何客户端把该报告当作确认步骤来执行。若不写明，一个点击即发 `DELETE /plugins/{name}` 的面板实现只满足 17.5，却从不为 Web 用户实际把关。为补上该缺口：Web_Panel 的移除流程 MUST 把来自 `DELETE /plugins/{name}`（或前置 `GET /plugins`）响应的受影响会话/技能信息渲染为显式确认步骤，并 MUST 等运维者确认之后*再*发出 `DELETE` 请求。这为面板镜像了需求 15 对 CLI `--yes` 强制要求的同一 warn-and-confirm 行为 —— 面板是该行为的第二个执行点，而不只是 API 发现项的渲染器。

### 10. MCP 映射 —— 仅增量 2

**目的**：把 `mcp.json` 映射到 museloop 内部 MCP 形状，使所有既有的按 provider 翻译原样适用。

museloop 的 MCP 通用语是 agent profile 的 `mcpServers` 字典（Claude/Q CLI 格式），`install_service.py` 与 `utils/opencode_config.py::translate_mcp_server_config` 已从中派生出每个 provider 的原生形式，`_inject_kiro_mcp_timeout` 调整 Kiro 的。因此映射目标就是*那个*形状，而不是逐个 provider：

```python
def map_mcp_config(root: Path, data_dir: Path, cfg: McpConfig) -> MappedMcpResult:
    """Agent Plugins mcp.json -> museloop mcpServers entries + per-entry findings."""
```

在此必须钉住的合规点：

- **`command` 是单个 token**（§7.2.1）：裸可执行名，或以 `./` 为根的插件相对路径。绝不做 shell 分词，绝不做占位符展开。
- **展开是单遍、非递归的**（§9.2）：仅 `${PLUGIN_ROOT}` 与 `${PLUGIN_DATA}`，仅出现在 `args` 元素、`env` *值*与 `cwd` 中。不展开 `env` 键、不展开 `command`、不展开 `url`、不展开 header 名或值。替换引入的文本不会被重新扫描。无法识别的 `${...}` 保持字面。这是正确性属性 **P9**。
- **与 museloop 自身插值的冲突必须被中和。** `services/install_service.py` 扫描 profile 内容中的 `\$\{(\w+)\}` 并解析 museloop 级变量。插件字面的 `${FOO}` 会被该 pass 捕获，违反 §9.2 的“clients MUST NOT perform any other placeholder or environment-variable expansion”。映射后的条目必须标记为已预展开，并从 profile 级插值中排除。
- **`env` 不得包含 `PLUGIN_ROOT`/`PLUGIN_DATA`**（§9.2）—— 这样的条目使该服务器无效。按 §9.1 的顺序，museloop 在应用配置的 `env` 之后由自己提供这两者。
- **`cwd` 省略时默认为插件根**，否则必须以 `./` 为根、`${PLUGIN_ROOT}` 为根或 `${PLUGIN_DATA}` 为根，并在展开后对照相应根做包含性校验。
- **传输能力矩阵。** §7.2.1 要求 `stdio`/`streamable-http` 至少其一；museloop 的各 provider 能力不一。按 §7.2.2 规则 4，声明传输不受目标 provider 支持的服务器**被跳过并报告**，不做故障转移 —— §7.2.1 明确把回退留在格式之外。
- **密钥。** §7.2.1/§9.2 禁止在 `env` 与 `headers` 中出现凭据。规范不要求客户端拒绝它们，所以 museloop 在值看起来像凭据时发出**警告级发现项**，不阻塞。`services/secret_gate.py` 仍是真实密钥的受认可通路。

#### 10a. MCP 投递 —— 本节预设的消费方

`map_mcp_config` 产出条目；总得有东西*投递*它们。本节架构较早版本 —— “映射目标是 agent profile 的 `mcpServers` 字典” —— 没有实现：映射器的输出到达 `PluginValidationReport.mcp_servers`，被序列化进 `--json` 输出，然后到此为止。没有任何代码把它写进 profile，这也让预展开标记在生产中不可达，因为它的唯一用途就是被 `install_service` 的插值 pass 看到并跳过。`agent_plugins/mcp_delivery.py` 就是那个消费方，它是 `projection.py` 的 MCP 对应物：

| | 技能 | MCP 服务器 |
|---|---|---|
| 模块 | `projection.py` | `mcp_delivery.py` |
| 投递进 | `SKILLS_DIR`（共享存储） | 每个 profile 的 `mcpServers` |
| 之后会被 provider 重新读取吗？ | 会 —— 每次启动 | **不会** —— 安装时烘焙进 provider 配置 |
| 冲突规则 | 先存在者胜，然后插件名最小者胜 | 相同 |

**决策：在 profile 构建时从已安装根重新映射，不把映射持久化进 `PluginRecord`。** 两者都可行，记录是更小的 diff。选择重映射是因为持久映射会以无人能察觉的方式变陈旧：`PLUGIN_DATA`/`PLUGIN_ROOT` 展开是嵌在 `args`/`env`/`cwd` 中的*绝对路径*，因此在某个 `MUSELOOP_HOME_DIR` 下写成的记录，若 home 迁走，会交给 provider 一批已不存在的路径；从更新来源 `--force` 重装会继续提供旧记录的服务器；运维者手工编辑已安装树后，记录与树不一致却毫无信号。重映射使投递集合成为“磁盘此刻是什么”的纯函数 —— 与 `projection.py` 靠重建而非打补丁获得的属性相同。代价是每个已安装插件多一次 JSON 读取加一次离线 schema 校验，只在安装/刷新路径支付；**需求 13.5 的禁令针对新增的启动时文件系统工作，而这里一个都没加。**

**后果：移除需要显式刷新。** 因为 `mcpServers` 被烘焙进 provider 配置且从不重读，`installer._refresh_agent_artifacts` 在安装与卸载时都重新物化每个 museloop 管理的已安装 agent（经由 `install_service.refresh_installed_agents_for_plugin_mcp`）。没有它，插件的服务器只能到达*在该插件之后*安装的 agent，而一个已卸载插件的服务器会滞留在每个曾写入它们的 provider 配置里，指向已不存在的 `PLUGIN_ROOT`。刷新重放真实的 `install_agent`，而不是逐个 provider 打补丁，因为打补丁意味着为每个 provider 的 MCP 形状再实现一遍 —— 正是本节“以通用语为目标”的选择要避免的按 provider 重复。**重放传入 `preserve_recorded_provider=True`，并且是唯一这样做的调用方**（规范 `pr584-review-fable` R9）：`install_agent` 还会把它为之安装的 provider 记入本地存储副本的 frontmatter，而该记录是来源凭据 —— 它回答“运维者选了哪个 provider”。循环的 provider 参数描述的是一个已存在的产物，而不是任何人做出的选择，所以没有这个关键字，为两个 provider 安装的 agent 会在每次插件添加、每次插件移除时，被重记成循环最后访问的那条腿。

**但重跑 `install_agent` 并不能为每个 provider 完成移除 —— 配置*形状*不同。** 重放对一个已撤回服务器的效果取决于每个 provider 如何持久化 MCP 配置：

- **Kiro（`<name>.json`）与 Copilot（`<name>.agent.md`）在每次重放时整体重写**（`model_dump_json`、`frontmatter.dumps`）。不再出现在 `profile.mcpServers` 中的服务器只是不被写出，所以移除免费完成。
- **OpenCode 的共享 `opencode.json` 是被就地编辑的。** `upsert_mcp_server` 只做 upsert，整棵树里没有任何 `remove_mcp_server` —— 没有东西从 `mcp` 段删除。因此止步于“重跑安装”的刷新，会留下已移除插件的服务器条目（`enabled: true`），其 `command` 指向移除刚刚删掉的 `PLUGIN_ROOT`。可观测的伤害（已验证 —— 见下面的偏离）是：*每次* OpenCode 启动都出现失败的 `posix_spawn`/ENOENT 与 “server unavailable” 警告，永久存在，对每个曾安装又移除的插件都如此。**发现 1。**

**决策（发现 1）：就地禁用，不删除 —— 选项 3。** 移除时 OpenCode 分支把已撤回服务器的 `"enabled": false`（`opencode_config.disable_mcp_server`），而不是删掉键。权衡了三个选项：(1) 在安装记录中记下投递过的服务器名并精确剪除；(2) 用 `x-museloop-plugin` 键标记 museloop 管理的条目并按标记剪除；(3) 就地禁用。选项 3 是能阻止伤害的最小影响面，且绝不删除 museloop 可能并不拥有的键；1 和 2 仍是最终清理方案，它们还会*移除*这条惰性条目。`_materialize_opencode_mcp` 执行对账：由于插件服务器被统一投递给每个 museloop 管理的 agent，某服务器不在某个 agent 的合并集合中即意味着其插件已消失，任何 `mcp` 条目若其 command 解析到插件存储内，则被禁用。

**决策（发现 2）：安装时守卫共享命名空间。** `merge_plugin_mcp_servers` 的“profile 永远胜出”规则作用域是*agent profile 的* `mcpServers`；OpenCode 的共享 `opencode.json` 是该规则从来看不到的第二个命名空间，所以一个与服务用户手写条目同名的插件服务器会被静默覆盖 —— 静默破坏用户数据，是两项发现中更严重的一项。`_materialize_opencode_mcp` 现在拒绝覆盖它无法证明是 museloop 放置的条目：由插件派生、但与外来的条目冲突的服务器会被丢弃，并给出 `mcp_delivery.opencode_config_collision` 发现项，把 profile 冲突策略镜像到共享配置中。幂等重放得以保留 —— 与 museloop 将写入的内容逐字节相同的条目，或一个正被重新启用的 museloop 已禁用插件存储条目，都算 museloop 所有（`opencode_config.is_museloop_owned_mcp_entry`）。

**决策（发现 2，评审 3）：同一所有权规则经“记录的授权”管辖 `agent.<id>`。** 上面的守卫保护了 `mcp` 命名空间，但*授权*侧仍假定 museloop 完全拥有 `agent.<id>`：`upsert_agent_tools` 替换整个 `tools` 映射，`remove_agent_tools` 弹出整个条目，销毁用户的 `model`/`prompt`/`temperature` 以及他们为 museloop 安装的 agent 写下的任何工具策略 —— 与发现 2 同类的静默用户数据丢失，且发生在 museloop 明确记录为可手工编辑的文件上。两者现在都改为对账：非 museloop 放置的键被原样复制过去，可撤回集合是**记录的**授权与 `mcp` 条目已在用的插件存储包含性证明的并集。权衡过的选项：(a) 仅包含性证明 —— 它在移除之后*确实*能撤回插件服务器的授权，因为 `mcp` 条目（被禁用）存活且存储内路径完好，所以包含性仍能证明它；包含性无法证明的是 **profile** 声明的服务器的授权，首当其冲是 `museloop-mcp-server*`，其条目从不解析到存储内，于是停止声明某服务器的 profile 会让该授权永远滞留；(b) 在 `agent.<id>` 下加 `x-museloop-grants` 键 —— 把 museloop 的记账放进用户可见、用户可编辑的条目，而同级 `mcp` 条目是 `additionalProperties: false`，文件内没有一致的位置放它；(c) 从形状推断所有权（`<name>*: true`）—— 用户自己的 `"user*": true` 形状完全相同，这会凭猜测删除用户数据，正是要修的失败；(d) 在 `PluginRecord` 上加一行 —— 授权是按 *agent* 而非按插件，且会重新扩大 `store.update_projected_names` 已关闭的并发面。**选定：`opencode.json` 旁的 `museloop-grants.json` sidecar**（`{"version": 1, "agents": {"<id>": ["<name>*", ...]}}`），原子写入，路径在调用时从 `OPENCODE_CONFIG_FILE` 派生，因此它永远跟随它所属的配置文件（生产中无配置目录覆盖；派生存在是为了测试隔离无法被绕过）。放在配置旁而非存储内，因为两者必须同生共死 —— 被抹掉的 `MUSELOOP_HOME_DIR` 加上幸存的 `opencode.json`，正是陈旧授权否则会永久无法移除的情形。sidecar 缺失或损坏时警告并降级为仅靠包含性（绝不让安装失败），这也让 sidecar 之前的安装可清理。无法证明的 `<name>*` 键被原地保留而非删除；该残留是保守方向，与 `mcp` 侧策略一致。

**`mcp` 条目的所有权也被记录（#1154）。** 在 #1154 之前，本段记录了一条残留限制：授权所有权被记录，但 `mcp` 条目所有权只有存储包含性启发式，所以在另一个 `MUSELOOP_HOME_DIR` 下写入的 museloop 条目指向旧存储，无法与用户条目区分。它只在冲突时被报告，从不更新、从不被禁用。现在同一个 `museloop-grants.json` sidecar 载有一个顶层 `"mcp"` 映射，`{"<server>": "sha256:<hex>"}`，由 `opencode_config.record_mcp_entry` 为 `_materialize_opencode_mcp` 写出的每个插件派生条目写入。记录是条目的指纹而非其名称，因为这两类对象性质不同：授权键是没有内容可比较的裸名，而 `mcp` 条目有内容，一旦用户重写 museloop 曾写过的条目，其摘要就失效；除非重写后仍指向当前插件存储（未变的包含性证明），该条目此后即属用户。`enabled` 被排除在摘要之外，因为 museloop 自己在移除与重装时翻转它。当前字节与记录指纹匹配的条目，只有在其 `PLUGIN_ROOT` 所指的插件根已消失时才算 museloop 的（`is_orphaned_recorded_mcp_entry`）：此时 `is_museloop_owned_mcp_entry` 在冲突时接受它，移除对账会禁用它。只要该根存在，记录什么也证明不了，因为 `~/.aws/opencode` 不跟随 `MUSELOOP_HOME_DIR`：两个活着的 home 共享一个 `opencode.json` 与一个 sidecar，而记录并不说明是哪个 home 写的条目，所以 home B 若把 home A 的活条目当作已撤回就会禁用它，而接受它又会把它重写成 home B 的存储（#1253 评审）。只记录插件派生条目，因为插件服务器被投递给每个 museloop 管理的 agent，正是这种统一性让“不在该 agent 的目标集合中”意味着“已撤回”；profile 声明的服务器属于单个 agent。包含性（`entry_within_roots`，纯文本的 `Path.relative_to` 检查，在 `PLUGIN_ROOT` 目录被删除后仍成立）作为第二证明保留，所以记录之前写入的条目、或 sidecar 丢失之后写入的条目，仍与从前一样可管理。两个证明都覆盖不到的条目属于用户。仅改变 `enabled` 的用户编辑仍然匹配，所以用户手工重新启用的已撤回服务器会在下次安装时再次被禁用。记录使选项 1 的剪除成为可能，但 #1154 不删除任何东西：已撤回条目仍就地禁用而非移除，记录的行也不被剪除。`record_mcp_entry` 以 fail-closed 方式读取 sidecar，自 #1271 起同一次安装中的授权写入方（`_record_grants`）也如此：它读不到的 sidecar 被原样保留，并给出点名它的警告，而 `test_fail_closed_config_rewrites.py` 不再把它列为 #737 的活实例。**作为显式偏离记录：** `enabled: false` 闸门是压缩后 OpenCode 包中的第三方行为，*任何 museloop 侧测试都抓不到*。已在发布源码中验证（两个严格的 `enabled === false` 闸门在唯一 spawn 路径之前返回），并用会触发的阳性对照做了实证，且在 [`opencode-verification.md`](opencode-verification.md) 中**钉到 OpenCode 1.18.15**；版本升级就是重新验证的提示。由于闸门是严格的 `=== false`，helper 写入真实的 JSON 布尔值，绝不通过丢弃 `type` 来禁用（那样 OpenCode 会在每次启动时刷日志）；museloop 侧依赖的不变量 —— 是布尔值而非 `"false"`/`0` —— 由一条单元断言钉住，使未来把它字符串化的“优化”会大声失败。

**根已消失测试的局限（#1253 评审、#1272 评审）。** `is_orphaned_recorded_mcp_entry` 把“插件根在磁盘上”读作“写此条目的 home 是活的”。有四种状态会让活 home 的根看起来消失，于是共享 `~/.aws/opencode` 的另一个 home 可能把该 home 的条目当作孤儿。(1) 强制更新内部的窗口：`InstalledPluginStore._publish_locked` 先把旧根改名移开（`store.py:259`），再把新副本改名就位（`store.py:262`），所以另一个 home 中在两次 rename 之间运行的安装找不到根。进程持续运行期间，该窗口就是两次同文件系统 rename 之间的时间。(2) 进程在该窗口内停止，例如 `SIGKILL`、OOM killer 或断电：没有东西恢复根，也不显示错误。旧字节留在 `.<name>.replaced.<pid>` 中，正如 `publish` 的 docstring 所述（`store.py:205-210`），直到运维者把它们移回。(3) 恢复失败：若第二次 rename 失败，或其后安装记录写不进去（新根随即被移除，`store.py:314`），且把旧根移回也失败（`store.py:271`、`:316`），根会持续缺失，直到运维者手工移回备份；错误信息会点名要移动的 `.<name>.replaced.<pid>` 目录。(4) 插件根位于未挂载的卷上。在每种状态下，后果取决于另一个 home。没有该插件的 home B 会禁用 home A 的条目；home A 在其根回来后的首次安装会重新启用它，因为该条目在 home A 自己的存储内（包含性证明）。在状态 (2) 中，home A 在此之前收不到信号：它自己的安装成功，而条目保持禁用、其授权被撤回。有该插件的 home B 会把条目改写到自己的存储；home A 随后为该服务器报告冲突，其 agent 在 OpenCode 上失去 `@<server>` 授权，因此在 home B 的插件根消失前无法使用该服务器。没有代码守卫这些状态：第一种很短，除非进程在其中停止；其余需要运维者恢复备份或卷。另外，`MUSELOOP_HOME_DIR` 改变而旧目录仍在磁盘上的 home，在旧插件目录被删除前看起来像活 home，与 #1154 之前一样：有该插件的新 home 报告冲突，既不认领也不重写条目；没有该插件的新 home 什么也不报告，并让该条目保持启用。

**决策（评审 3）：provider 矩阵是派生的并受守卫，不是手工维护的。** 基线分支上已有三个 provider —— `omp`、`grok_cli`、`mcode` —— 拥有原生 `profile.mcpServers` 序列化器并在启动时重读 profile，形状与此前评审接入的五个相同，却未接入任何目标，也没有 `PROVIDER_TRANSPORTS` 行。什么都没失败，因为“哪些 provider 会投递”的每个陈述都是手写列表：传输表、真实产物矩阵、`test_delivery_equivalence` 的已审计 stdio-only 集合各自独立漏掉了它们，且产物矩阵还为每个用例套了 `except Exception: pytest.skip(...)`，所以构建不出来的用例报绿。四条守卫取代该惯例：(a) `set(PROVIDER_TRANSPORTS) == {p.value for p in ProviderType}`，使“缺失”不再意味着“静默继承 `DEFAULT_TRANSPORTS`”；(b) 每个 `ProviderType` 值必须恰好落在一个投递桶里（启动产物类 / 定制类 / 安装时 / 无 MCP 路径）；(c) 对 `providers/*.py` 的 **AST 守卫** —— 任何源码提到 `mcpServers` 的模块中，每个 `load_agent_profile(...)` 调用都必须是 `_with_plugin_mcp(...)` 的唯一位置参数，且其 provider 键等于该模块的 `ProviderType` 值（从不提 `mcpServers` 的模块自动豁免，所以 `hermes`/`mock_cli`/`kiro_cli`/`opencode_cli` 不需要白名单）；(d) 等价套件的已审计 stdio-only 集合被断言等于从表派生的集合。`pytest.skip` 变成 `pytest.fail`，并配一个合成 home 与打桩的 `shutil.which` —— 这立刻暴露 `cursor_cli` 的用例其实从未真正检查其产物（Cursor 经由 `--plugin-dir` *目录*投递，而通用搜索只打开 `.json` token）。

**接入那三个 provider 引出两道“provider 无法表达该值”闸门。** provider 自己的配置格式可能拒绝规范允许的值，而失败会落在*终端创建*期间，所以放行它的代价是失去整个 agent 而不是一个工具。因此两者都是跳过并报告。(1) **完全没有 MCP 路径** —— `hermes` 与 `mock_cli` 得到 `frozenset()` 而非 stdio-only，为它们映射的文档每个服务器产出一条 `mcp.provider_unsupported`。用独立代码报告，而不是 `mcp.transport_unsupported`，因为后者命名一种传输并列出支持的传输，读起来像是运维者可采取行动的建议；此处任何传输都无济于事。(2) **服务器名** —— `PROVIDER_SERVER_NAME_PATTERNS` 携带 `mcode` 的 `^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$`，在 `_map_entry` 中与传输规则并列检查，发出 `mcp.server_name_unsupported`。该模式从 `minimax_code.py` 移出并被 import 回来，使闸门与会抛错的序列化器不会漂移出缝隙。当两套词汇只是*不同*时，翻译优于拒绝：`GROK_URL_TRANSPORTS` 把 museloop 的 `streamable-http` 映射到 Grok 的 `http`，这正是把 `grok_cli` 列为全传输安全的原因。并发评审提到的 Codex 裸 TOML 键与 Kimi 的 `transport` 项属同类，`PROVIDER_SERVER_NAME_PATTERNS` 就是它们该去的地方；此处不在范围内。

**合流点，以及为什么恰好在那里。** 在 `install_agent` 中 provider 解析之后、museloop 的 `${VAR}` 解析 pass 之前。放在 provider 解析之后，是因为传输矩阵依 provider 而变（OpenCode 只承载 stdio，所以基于 url 的服务器必须只对该 provider 跳过 —— 否则 `translate_mcp_server_config` 会把它压成空 command，看起来像已配置，比缺席更糟）。放在解析 pass 之前，是因为预展开标记存在的意义就是被它读取；之后合并会让标记不被读取并泄漏进 provider 配置文件。

## 数据模型

```python
@dataclass(frozen=True)
class PluginManifest:
    """Validated view of plugin.json. Closed per §5.2."""
    schema_id: str                  # required (§5.3)
    name: str                       # required, §5.5 constraints
    version: str | None = None
    description: str | None = None
    author: Author | None = None    # only name/email/url (§5.4)
    homepage: str | None = None
    repository: str | None = None
    license: str | None = None
    keywords: tuple[str, ...] = ()
    # extensions is intentionally NOT modelled in Increment 1: museloop implements no
    # namespace, and §8.1 requires ignoring unimplemented ones WITHOUT validating
    # their contents. Modelling it would invite validating it.

class Severity(str, Enum):     # str-mixin, not StrEnum: requires-python is >=3.10
    FATAL = "fatal"        # plugin rejected (§11.3 rule 2)
    SKIPPED = "skipped"    # one component type / entry / skill dropped
    WARNING = "warning"    # reported, nothing dropped
    INFO = "info"

@dataclass(frozen=True)
class Finding:
    severity: Severity
    code: str               # stable, machine-readable, e.g. "manifest.unknown_field"
    spec_ref: str           # e.g. "§5.2" — every finding cites the clause it enforces
    message: str
    path: str | None = None # plugin-root-relative

@dataclass(frozen=True)
class DiscoveredSkill:
    name: str
    directory: Path         # absolute, contained in plugin root
    projected_as: Path | None = None

@dataclass(frozen=True)
class PluginValidationReport:
    root: Path
    loadable: bool                       # False iff any FATAL finding
    manifest: PluginManifest | None
    skills: tuple[DiscoveredSkill, ...]
    mcp_present: bool
    mcp_servers: tuple[MappedServer, ...]   # empty in Increment 1
    findings: tuple[Finding, ...]

@dataclass(frozen=True)
class PluginRecord:
    """Install record persisted at AGENT_PLUGINS_DIR/.state/<name>.json."""
    name: str
    version: str | None
    source: PluginSource
    resolved_ref: str | None            # git commit SHA when applicable
    installed_at: datetime
    schema_id: str
    skill_names: tuple[str, ...]
    projected_skill_names: tuple[str, ...]   # subset actually projected
    findings: tuple[Finding, ...]
```

**值得明确点出的校验规则：**

- 每个 `Finding` 都带 `spec_ref`。这不是装饰：它让实现可在评审期间对照规范审计，也是合规测试套件所断言的。
- `loadable` 是派生的（`not any(f.severity is FATAL ...)`），绝不单独设置 —— 否则两者可能不一致。
- `projected_skill_names ⊆ skill_names`，差异由一条 `SKIPPED` 发现项解释 —— 即冲突情形。

## 时序图

### 安装

```mermaid
sequenceDiagram
    participant U as User (CLI / web)
    participant IN as installer
    participant RS as resolver
    participant VA as validation
    participant SC as pinned schemas (disk)
    participant ST as InstalledPluginStore
    participant PJ as projection
    participant SI as skill_injection (existing)

    U->>IN: install(source, force)
    IN->>RS: resolve(source, staging)
    RS-->>IN: staged dir (+ resolved ref)
    IN->>VA: validate_plugin(staging)
    VA->>SC: read plugin.schema.json (no network)
    SC-->>VA: schema
    VA-->>IN: PluginValidationReport

    alt not loadable
        IN-->>U: report (FATAL findings)
        Note over ST: installed set UNCHANGED — nothing was published (P4)
    else loadable
        IN->>ST: publish(staging, record, force)  %% stage → atomic rename
        ST-->>IN: PluginRecord
        IN->>PJ: rebuild_projection()
        PJ-->>IN: projected / skipped-on-collision
        IN->>SI: refresh_all_museloop_managed_agents()
        Note over SI: keeps baked Copilot .agent.md catalogs current,<br/>same call museloop skills add already makes
        IN-->>U: report + record (incl. non-fatal findings)
    end
```

### 终端启动时的投递（不新增通路）

```mermaid
sequenceDiagram
    participant TS as terminal_service.create_terminal
    participant SK as utils/skills.py
    participant FS as SKILLS_DIR (with projected links)
    participant PV as provider

    TS->>SK: build_skill_catalog(profile.skills)
    SK->>FS: scan _skill_search_dirs()
    FS-->>SK: builtin + user + projected plugin skills
    SK-->>TS: catalog text

    alt runtime-catalog provider (Claude / Codex / Kimi / Antigravity)
        TS->>PV: create_provider(..., skill_prompt=catalog)
    else Kiro CLI
        Note over PV: reads the skill:// globs written at install time —<br/>they traverse projected links, only the glob list changed
    else OpenCode
        Note over PV: reads OPENCODE_CONFIG_DIR/skills -> SKILLS_DIR, unchanged code
    else Copilot
        Note over PV: catalog already baked into .agent.md by the install-time refresh
    end
```

## 故障隔离与报告

故障隔离是**一等、可观测**的行为，不是尽力而为的性质。下列每个边界都由具名正确性属性断言。

| 场景 | 行为 | 规范 | 可观测 |
|---|---|---|---|
| `plugin.json` 缺失 / JSON 无效 / 必填字段错误 / `$schema` 无法识别 | 拒绝插件；不发布任何东西 | §5.3、§5.2、§11.3.2 | `loadable=false`，已安装集合逐字节不变 |
| 未知顶层 manifest 字段 | **非致命**；报告并忽略；插件加载 | §5.2 | `loadable=true` + `WARNING` 发现项 |
| `extensions` 不是对象 | **非致命**；报告并忽略 | §8.1 | `loadable=true` + `WARNING` 发现项 |
| `extensions` 中是 museloop 未实现的命名空间 | 忽略**且不校验内容** | §8.1 | 完全没有发现项 |
| `skills` 存在但不是目录 | 技能类型无效；其他类型仍加载 | §6.2 | `SKIPPED` 发现项，MCP 不受影响 |
| N 个技能中有一个无效 | 该技能被跳过；其余 N−1 个投递 | §7.1 | **P7** |
| `SKILL.md` 符号链接逃逸插件根 | 该技能被跳过 | §4.1、§7.1 | **P3** |
| `mcp.json` 存在，增量 1 | 报告为不支持；技能仍投递 | §11.3.1 | **P6** |
| `mcp.json` 无效或与 `plugin.json` 版本不匹配 | 该插件 MCP 禁用；技能仍投递 | §7.2.2.2、§10.1 | 技能数量不变 |
| 某个 MCP 服务器条目无效 / 传输不支持 | 该条目被跳过；同级条目加载 | §7.2.2.3–4 | 逐条目发现项 |
| MCP 服务器启动 / 连接 / 鉴权失败 | 其他服务器与组件继续加载 | §7.2.2.5 | 终端仍能启动 |
| 投射技能名与内置 / 用户添加技能冲突 | 跳过投射；先存在者胜 | museloop 策略 | **P8** |
| 两个插件声明同一技能名 | 插件名字典序最小者胜；落败者被跳过并留发现项；跨重建与安装顺序稳定 | museloop 策略 | **P8** |
| 会话活跃时投射技能被移除 | 移除警告并要求确认；清扫绝不向终端创建抛异常 | museloop 策略 | W5 / W7 验收 |
| 任一步骤安装失败 | 已安装集合与投射不变 | §11.3.3 | **P4** |

**任何插件失败路径都不得向会话抛异常。** 投递侧入口（`build_skill_catalog`、`_skill_search_dirs`、`list_skills`）本已跳过无效技能文件夹并 `logger.warning` 而非传播；投射的插件技能继承该行为，悬空投射被清扫而非抛出。报告进入日志、安装记录、`museloop plugin list` 与 Web 面板。

## 正确性属性

这些属性用 `hypothesis` 演练，它**已是开发依赖**（`pyproject.toml` 的 `[dependency-groups] dev`），且已在 `test/services/agui/test_*_property.py` 中使用 —— 因此是沿用既有 property-test 惯例，而非引入新惯例。下列每条属性都点明它守护的规范条款。

### 属性 1：校验全域性（P1）

**验证：需求 5.1、5.2、5.3、5.4**

对任意生成的目录树（任意字节作 `plugin.json`、任意嵌套、符号链接环、不可读权限、零字节文件、非 UTF-8）：

```python
report = validate_plugin(root)          # never raises, always terminates
assert isinstance(report, PluginValidationReport)
assert report.loadable == (not any(f.severity is Severity.FATAL for f in report.findings))
```

### 属性 2：致命性分类（P2）

**验证：需求 6.1、6.2、6.3、6.4**

规范：§5.2、§8.1、§11.3.2。对本来有效的 manifest，注入一个未知顶层字段，或把 `extensions` 替换为非对象，得到 `loadable is True` 并附带一条发现项。任何*其他* schema 违规得到 `loadable is False` 与零个已发现组件。

### 属性 3：包含性（P3）

**验证：需求 7.1、7.2、7.3、7.4**

规范：§4.1。对每个 `DiscoveredSkill.directory`、每个解析后的 MCP `command` 路径与每个解析后的 `cwd`：

```python
assert os.path.realpath(p).startswith(os.path.realpath(root) + os.sep) or \
       os.path.realpath(p) == os.path.realpath(root)
```
生成器必须包含 `../` 逃逸、绝对路径，以及既指向根内也指向根外的符号链接 —— §4.1 允许根内的，并要求拒绝根外的。

### 属性 4：隔离（P4）

**验证：需求 9.2、9.3、9.4**

规范：§11.3.3。对任意无效插件 `P` 与任意既有已安装集合 `S`：

```python
before = snapshot(AGENT_PLUGINS_DIR, SKILLS_DIR)
outcome = install(P)
assert not outcome.installed
assert snapshot(AGENT_PLUGINS_DIR, SKILLS_DIR) == before
```

### 属性 5：幂等性（P5）

**验证：需求 10.1、10.2、10.3、10.4**

`add(X)` 后 `add(X, force=True)` 产生的存储状态与单次 `add(X)` 相同。`add(X)` 后 `remove(X)` 精确恢复 `add` 之前的状态，除了 `AGENT_PLUGIN_DATA_DIR/X`，它除非 `--purge-data` 否则留存（§9.1 两者都允许；museloop 的规则明确，因此该属性可判定）。

### 属性 6：仅技能合规性（P6）

**验证：需求 11.1、11.5**

规范：§6.2、§11.2。对任意具有有效 manifest、≥1 个有效技能，且**没有** `mcp.json` 的插件：`loadable is True`，每个技能都被发现并投射，`mcp_present is False`，且没有发现项严重度为 `FATAL`。

### 属性 7：同级独立性（P7）

**验证：需求 12.1、12.2**

规范：§7.1。对具有 N 个技能目录、其中 k 个无效的插件：恰好发现 N−k 个，恰好 k 个产生 `SKIPPED` 发现项，且已发现集合与目录迭代顺序无关。

### 属性 8：投射不遮蔽与确定性冲突赢家（P8）

**验证：需求 14.1、14.2、14.3、14.4、14.5**

**不遮蔽。** 对任意既有 `SKILLS_DIR/<name>`（内置或用户添加）与任意提供名为 `<name>` 技能的插件：安装后，`load_skill_content(<name>)` 返回**先存在的**技能内容，且有一条 `SKIPPED` 发现项点名该冲突。

**插件之间的确定性赢家。** 对任意插件集合 `{P₁ … Pₙ}`，其中 k ≥ 2 个提供名为 `<name>` 的技能，且没有先存在的 `SKILLS_DIR/<name>`：

```python
winner = min(claimants, key=lambda p: p.name)      # lexicographic on manifest name
assert owning_plugin(name) == winner.name  # local test oracle
assert sum(1 for f in findings if f.code == "projection.plugin_collision") == k - 1
```

**稳定性。** 赢家对重派生与历史都不变：

```python
# (a) repeated rebuilds of an unchanged installed set
first = rebuild_projection(); again = rebuild_projection()
assert first == again                       # idempotent, no flip

# (b) any permutation of install order
for order in permutations(plugins):
    fresh_store(); [install(p) for p in order]
    assert owning_plugin(name) == expected_winner
```

生成器必须产出对迭代顺序有敌意的插件名集合（只有最后一个字符不同的名字、创建顺序与排序顺序相反的名字），使误以 `installed_at` 或 `scandir` 顺序为键的规则在排列条款上失败，而不是侥幸通过。

**转换警告。** 每当排列测试对某技能名的预期赢家与该安装集先前一次重建记录的赢家不同（即重建序列在先前的赢家已投射之后又安装了字典序更小的新主张者），除了落败者上的 `SKIPPED` 发现项外，还要断言有一个 `WARNING` 级发现项点名先前赢家与新赢家：

```python
before_winner = owning_plugin(name)          # winner under the prior installed set
install(new_earlier_claimant)
after_winner = owning_plugin(name)
if before_winner is not None and after_winner != before_winner:
    assert any(f.severity is Severity.WARNING and f.code == "projection.winner_changed"
               and before_winner in f.message and after_winner in f.message
               for f in findings)
```

### 属性 9：展开健全性（P9）—— 增量 2

**验证：需求 18.1、18.2、18.3**

规范：§9.2。对含 `${PLUGIN_ROOT}`、`${PLUGIN_DATA}` 以及任意其他 `${...}` 的任意字符串：展开只替换两个可识别占位符、是单遍的（替换引入的文本不被重新扫描 —— 通过向 `PLUGIN_DATA` 种入字面 `${PLUGIN_ROOT}` 验证）、保持不可识别占位符字面，且绝不改动 `env` 键或 `command`。

### 属性 10：跨 provider 投递等价（P10）

**验证：需求 13.2、13.6、13.7**

对每个 provider，agent 可达的技能名集合等于 `builtin ∪ projected(valid plugin skills)`，对通过 museloop 技能发现扫描获得目录的 provider 还要加上 `extra_dirs` —— 对照每个 provider 的真实产物断言：运行时目录文本、Kiro agent JSON 的 `resources` glob 展开、OpenCode 符号链接遍历，以及 Copilot `.agent.md` 正文。

`extra_dirs` 项依 provider 而变，因为 Kiro 与 OpenCode 拿到的是以 `SKILLS_DIR` 为根的路径（分别是 glob 与符号链接），而额外目录位于其外。这种不对称**早于 Agent 插件**就已存在 —— 零插件安装即可复现 —— 需求 13 已被修订以记录它，而不是让本特性承担一个无法满足的保证。见 requirements.md 中需求 13 下的修订说明。

它同时也是选择投射而非注册额外目录的最有力理由：被否决的备选会恰好继承这一盲点，让插件技能对 Kiro 与 OpenCode 都不可见。

### 属性 11：Schema 固定完整性与离线校验（P11）

**验证：需求 4.2、4.3、4.4**

随包内置的 schema 字节哈希等于 `PIN.json` 中的值；并且在测试夹具层面阻断所有 socket 操作的情况下，`validate_plugin` 仍成功 —— 证明 §5.2 的不得获取要求。

## 错误处理

| 条件 | 响应 | 恢复 |
|---|---|---|
| 来源不可达（路径错误、git 失败） | `ClickException` / HTTP 400，附底层消息 | 用户改正来源；未暂存任何东西 |
| 插件不可加载 | 渲染完整报告，退出码非零，不发布任何东西 | 用户修好插件；`museloop plugin validate` 重新校验而不安装 |
| 与已安装插件名称冲突 | 拒绝，提示 `--force` | 与 `museloop skills add` 一致 |
| 投射与内置或用户添加技能冲突 | 安装成功，该技能的投射被跳过并留发现项；先存在的技能继续解析 | 用户重命名插件技能，或移除冲突的那个 |
| 两个**插件**之间的投射冲突 | 插件名字典序最小者确定获胜；每个落败者得到 `projection.plugin_collision` 发现项并点名赢家 | `museloop plugin list` 显示来源；移除不需要的插件 |
| 活会话的 profile 引用投射技能时执行 `museloop plugin remove` | 报告受影响的会话与技能名，并要求确认（`--yes` 跳过）；随后继续移除 | 运维者先结束或关闭会话，或接受瞬时陈旧引用风险 |
| 不支持创建符号链接（Windows） | 回退到复制模式并警告 | 设置中的 `skills.projection_mode: "copy"` |
| **投射技能名处存在常规文件** | 绝不删除、绝不覆盖；`projection.sweep_skipped_unmanaged` / `projection.target_not_ours`。museloop 只放置符号链接与目录，所以该处的文件按构造不属于它 —— 整齐不是删除的许可 | 若运维者想让插件技能被投射，则自行删除该文件 |
| **复制的投射被就地编辑，但仍是有效技能** | 标记摘要不再校验，于是 `_preexisting_skill_names` 把它归类为用户技能：选举时 `projection.preexisting_collision` **且**清扫时 `projection.sweep_skipped_unmanaged`。一个条件两条发现项是刻意保留 —— 它们回答不同问题（“插件技能未被投射” vs “museloop 放弃了对该名称的主张但未删除”），第二条是随后记录更新的审计轨迹 | 运维者删除该目录以取回插件版本，或保留编辑并将其视为用户技能 |
| **无法证明的目录且*不是*有效技能**（无 `SKILL.md`）、常规文件，或指向存储外的符号链接 | 选举从不归类它，因此 `_materialize` 拒绝它：`projection.target_not_ours` | 若运维者想让插件技能被投射，则自行移除该路径 |
| **在标记存在之前写入的复制投射** | 若仍与其源逐字节相同，则在下次重建时认领并重新标记；否则视为用户的 | 相同情形无需操作 |
| 悬空投射（存储被带外改动，或移除与启动竞争） | 在下次投射重建时尽力清扫；记录一条警告；**绝不向 `create_terminal` 抛异常** —— `list_skills` 以 `is_dir()`/`SKILL.md is_file()` 为门，断链对两者皆为 `False` | `museloop plugin list` 会触发一次清扫 |
| 清扫无法 unlink（权限、复制模式目录） | 以警告级别记录，清扫继续处理其余链接 | 运维者手工移除该路径；无任何阻塞 |
| 有效插件内的无效技能 | 技能被跳过，`logger.warning`，记录发现项 | 插件仍可用 |
| 存储被部分写入（安装中途崩溃） | 暂存目录为点号前缀，被 `list_installed()` 忽略 | 下次安装时清扫 |

## 测试策略

**单元。** 逐组件，镜像 `test/` 下的既有布局（`test/utils/test_skills.py`、`test/services/test_install_service.py` 是范本）：`test/agent_plugins/test_validation.py`、`test_containment.py`、`test_resolver.py`、`test_installer.py`、`test_projection.py`、`test_mcp_mapping.py`（增量 2），以及 `test_mcp_delivery.py`（增量 2 —— 投递接缝，经由 `install_agent` 驱动而非绕过它）。

**合规语料库。** 一个插件目录的夹具树 —— [故障隔离表](#failure-isolation-and-reporting)每行一个，各自断言确切的发现代码与 `spec_ref` 值。这是让合规性可评审而非口头断言的产物。上游 `agent-plugins-example` 包作为已知良好的正向夹具纳入。

**基于属性。** `hypothesis`，即上面的属性 P1–P11。P1 与 P3 需要自定义目录树策略（嵌套目录、指向内与外的符号链接、任意 manifest 字节）。

**Provider 集成。** 对 Kiro、Claude Code、Codex、Kimi、Antigravity、Copilot、OpenCode 各安装一个夹具插件，然后断言该 provider 的真实投递产物包含投射技能（P10）。既有测试已展示形状 —— `test/services/test_install_service.py` 已断言 Kiro 的 `skill://` 资源 glob，`test/services/test_terminal_service_full.py` 已断言哪些 provider 收到、哪些不收到运行时目录。

**D7 的回归守卫。** 一个断言事件插件界面未变的测试：`museloop.plugins` 入口点发现仍工作，`PluginRegistry` 仍可从 `museloop.plugins` import，且 `agent_plugins/` 中没有任何符号遮蔽 `plugins/` 中的符号。

**CI。** #573 要求 schema 在 CI 中**每个 PR** 都校验，所以这里具体点名，而不是留给 `make` 目标。步骤加入既有 **`.github/workflows/ci.yml`** 的 `Unit Tests` 作业，该作业已在拉取请求上运行，并已承载形状完全相同的仓库卫生步骤（`uv run python scripts/validate_markdown_links.py`）：

| 步骤 | 命令 | 何时失败 |
|---|---|---|
| Schema 固定漂移 | `make check-agent-plugins-schemas` | 随包内置 schema 字节不再哈希到 `PIN.json` |
| 包漂移 + 合规 | `make check-agent-plugin` | 任一包的生成树偏离其白名单/源，或任一包 `validate_plugin` 出现致命发现项 |

两个 `make` 目标仍是本地入口点，因此 CI 作业与开发者的推前检查运行完全相同的代码。它们与既有 `check-ext-apps-skills`、`sync_skills.py --check` 守卫同处一个作业。由于包是提交进仓库的，包漂移步骤同时充当“每个 PR 校验 museloop 自身 manifest 对照固定 schema”。

## 作者侧：museloop 作为 Agent Plugins

按决策 **D4**，生态的 `migrate-agent-plugin` 技能是记录在案的路径，遵循其增量迁移流程，而非重新实现。

### 现存的原型 manifest 不合规

仓库中已有 `skills/plugin.json`：

```json
{ "name": "museloop-skills", "description": "museloop development skills — ...", "version": "1.0.0", "author": { "name": "musey168" } }
```

它在三点上不符 v1：没有 `$schema`（§5.3 必填）；它位于 `skills/` **本身**，而不是插件根的子目录 `skills/`（§4.2、§6.1）；并且它不可作为插件根寻址。

**它同时也是惰性的 —— 仓库里和任何已知客户端中都没有东西读取它。** 三条独立确认：

- `scripts/sync_skills.py` 镜像的是显式 `SHIPPED_SKILLS` 白名单，内容是技能*目录名*（`skills/<name>/` → `src/museloop/skills/<name>/`）。位于 `skills/plugin.json` 的根级文件不是该列表中的目录，因此对镜像不可见 —— 它既不被读取、不被校验，也不随 wheel 发布。
- museloop 自己的技能加载器发现的是 **`SKILL.md` 文件夹**（`utils/skills.py::list_skills` 要求 `item.is_dir()` 与 `(item / "SKILL.md").is_file()`）；同级 JSON 文件不参与任何发现路径。
- 它**不在** `.claude-plugin/plugin.json` —— 该目录在仓库中不存在 —— 所以 Claude Code 风格的客户端（从该位置读取 manifest）也找不到它。

其字段形状（`name` / `description` / `version` / `author`，无 `$schema`）匹配更早的**客户端专属市场 manifest** 格式，而非 Agent Plugins 1.0.0 标准。所以最好的解读是：它是针对另一个生态格式的废弃尝试，在每种解读下都是惰性的。

迁移是**增量式**的：合规包与它并存构建，其有用元数据（`description`、`author`）被纳入合规 manifest。**退役发生在打包 PR 中** —— 在维护者签字前该文件*不*被删除，因为“本仓库没有东西读它”不能证明下游没人读。

### 两个包，而非一个

#573 的验收标准要求**两个**包，按受众拆分：

| 包 | 受众 | 用户故事 |
|---|---|---|
| `museloop` | **运维者** —— 从外部客户端驱动 museloop 的人 | “安装 profile、启动会话、给运行中的舰队发消息” |
| `museloop-contributor` | **贡献者** —— 扩展 museloop 自身的人 | 编写新 provider（`museloop-provider`）、编写事件插件（`museloop-plugin`，受 **M4** 影响），以及为仓库做贡献（`museloop-contributing`，有条件的 —— 见下） |

这一拆分不是装饰性的。运维者包的价值主张是“驱动一支舰队”；把仓库开发技能塞进去，会为每个安装它的外部 agent 扩大提示面，附带它永远不会用到的说明。保持分离意味着每个包的技能都服务同一个故事。

**`museloop-contributing` 是有条件的，当前不存在。** PR [#448](https://github.com/musey168/museloop/pull/448)（“feat(skills): add museloop-contributing skill”）在本修订时**仍开着且是草稿**，因此技能不在树中，本设计**不主张它存在**。贡献者包的白名单因此是构建脚本按包配置中的普通列表，所以 #448 落地时加入 `museloop-contributing` 只是改一行白名单加跑一次构建 —— 无需重构、无需新包、无需改 schema 或 CI。

**与 M4 的交互。** 贡献者包的*内容*乃至可能其*名称*都取决于 **M4**（`museloop-plugin` → `museloop-event-plugin`）。若重命名推进，白名单条目随之改变，打包的技能目录名也随之改变（技能文件夹名必须等于 frontmatter `name`）。若维护者还决定该包应专门限定于*事件插件*编写，包名本身也在讨论中。**因此 `museloop-contributor` 在 M4 之前是暂定的。**

### 包布局

一棵提交进仓库的生成式**多包**树，沿用 `scripts/sync_skills.py` 已经在用的“规范源 + 生成镜像 + `--check`”模式：

```text
agent-plugin/                        # parent directory — holds N packages, is not itself a plugin root
├── museloop/
│   ├── plugin.json                  # $schema pinned to 1.0.0, name "museloop"
│   ├── skills/                      # allowlisted copies of repo-root skills/<name>/
│   ├── mcp.json                     # Increment 2 ONLY
│   ├── LICENSE
│   └── CHANGELOG.md
└── museloop-contributor/                 # provisional name pending M4
    ├── plugin.json                  # $schema pinned to 1.0.0, name "museloop-contributor"
    ├── skills/                      # contributor-facing allowlist (no mcp.json — see below)
    ├── LICENSE
    └── CHANGELOG.md
scripts/build_agent_plugin.py        # builds ALL packages; --check drift guard covers ALL packages
Makefile: agent-plugin / check-agent-plugin
```

`agent-plugin/` 自身**不带 `plugin.json`** —— 它是容器，插件根是它的子目录。每个子目录都可被 `git` 解析器的 `--subdir` 独立寻址。

构建脚本接收**按包配置**：包名、manifest 字段、以及各自的技能白名单。一趟构建两者；`--check` 对两者做 diff，任一漂移即非零退出。一条覆盖两者的守卫，正是防止贡献者包在运维者包保持最新时悄悄腐化的原因。

提交进仓库而非仅构建时生成，有两个具体理由：无需构建步骤，clone 后即可 `museloop plugin add ./agent-plugin/museloop`；外部客户端可直接指向 GitHub 仓库的子目录 —— 这正是 `git` 解析器的 `--subdir` 支持被 museloop 自己的包演练的方式。

> **对本设计的偏离，是刻意实现的：每个包还带一个 Claude Code 兼容层。** 上面的布局只列标准的文件；实际构建出的包还包含 `.claude-plugin/plugin.json`（从 `plugin.json` 镜像的身份字段），运维者包还包含与 `mcp.json` 逐字节相同的 `.mcp.json`。对 Claude Code 2.1.226 的实证验证显示，它可以从标准布局发现 `skills/` 而无需改动，但只从 `.claude-plugin/plugin.json` 读取包身份、只从 `.mcp.json` 读取 MCP 服务器 —— 它严格的 `claude plugin validate` 直接拒绝根 manifest 布局，而市场安装路径容忍它。该兼容层恰好补上这个实测出的缺口。兼容 Agent Plugins 的客户端不受影响：§6.1 的固定组件位置不含点号前缀条目，固定的校验器对它们不产生发现项。符合规范的纯正替代 —— 按 §8.2 提供 `com.anthropic.claude-code/` 扩展目录 —— 被否决，因为 Claude Code 不读取扩展目录，那会让兼容层纯属装饰。两个文件都由 `build_agent_plugin.py` 从与根 manifest 相同的 `PackageConfig` 渲染，并处于同一 `--check` 漂移守卫之下，因此两个 manifest 不可能不一致。

#### 目录名与 #573 的偏离（有意为之）

#573 提议顶层 `plugin/` 目录，或者 `plugins/museloop/`。**本设计改用 `agent-plugin/`，偏离是有意的：**

- **`plugins/` 与未被触碰的事件插件系统正面冲突**（决策 **D7**）。`plugins/` 已经是 `src/museloop/plugins/**` 与 `examples/plugins/**` 的承载名；引入一个表示*Agent*插件的顶层 `plugins/`，等于在仓库根重新引入整个[命名与命名空间](#naming-and-namespacing)章节费力消除的歧义。
- **父目录本来就必需。** 有两个包（见上），单个插件根 `plugin/` 装不进两者。总得有东西把它们嵌套起来。
- **`agent-plugin/` 与模块位置决策一致。** 新代码住在 `agent_plugins/`，刻意*不*嵌套在 `plugins/` 下；包树出于同样理由使用同一个限定词。

在此明确记录，好让评审 #573 的维护者看到这是经过考虑的偏离，而不是起草失误。

#### `plugin.json` — 运维者包

```json
{
  "$schema": "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json",
  "name": "museloop",
  "version": "<synced from package metadata>",
  "description": "Drive museloop multi-agent sessions from any Agent-Plugins-compatible client. Prerequisites: the `uv` toolchain must be on PATH (the MCP server is launched via `uvx`), and a museloop API server must be running locally at http://127.0.0.1:9889 (`museloop-server`). All communication is localhost-only.",
  "repository": "https://github.com/musey168/museloop",
  "license": "Apache-2.0",
  "keywords": ["orchestration", "multi-agent", "museloop", "tmux"]
}
```

`name: "museloop"` 满足 §5.5。`version` 由构建脚本从包元数据同步，因此 `scripts/bump_version.py` 与插件不可能漂移。

#### `plugin.json` — 贡献者包

```json
{
  "$schema": "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json",
  "name": "museloop-contributor",
  "version": "<synced from package metadata>",
  "description": "Skills for extending museloop: authoring providers and event plugins. Development-facing; install the `museloop` plugin instead to drive sessions.",
  "repository": "https://github.com/musey168/museloop",
  "license": "Apache-2.0",
  "keywords": ["museloop", "development", "provider", "extension"]
}
```

`name: "museloop-contributor"` 满足 §5.5（小写、单个连字符、字母数字结尾）。它在任何增量中都不发布 `mcp.json`：编写类技能通过宿主 agent 自己的工具读写仓库文件，不需要 museloop 运行时，所以 `uv`/`museloop-server` 前置条件对这个包完全不适用。

### 包的前置条件（在 manifest 与文档中声明）

#573 要求把前置条件摆到明面上，而不是隐含。两者都是关于运维者包的可验证事实：

| 前置条件 | 原因 | 验证于 |
|---|---|---|
| `PATH` 上有 `uv` | `mcp.json` 以 `uvx` 作为其唯一 `command` token 调用（§7.2.1 禁止更复杂的写法），而包无法自带启动器 | 见下文 [`mcp.json`](#mcpjson--increment-2) |
| `http://127.0.0.1:9889` 上有 museloop API 服务器 | 每个 ops 工具都是对该服务器的 HTTP 调用；ops 服务器自身的 `FastMCP` instructions 写着 “Requires the museloop API server running at localhost:9889” | `constants.py` 第 349 行 `SERVER_PORT = int(os.environ.get("MUSELOOP_API_PORT", "9889"))`，第 353 行 `API_BASE_URL = f"http://{SERVER_HOST}:{SERVER_PORT}"`；`ops_mcp_server/server.py` 模块 docstring/instructions |

两者都进入运维者包 manifest 的 `description`（见上）**以及** `docs/agent-plugins.md`，那里还会按 #573 最后一条验收标准重申**仅本机（localhost-only）** 姿态：`SERVER_HOST` 默认 `127.0.0.1`，插件永不访问远程端点，包中没有任何东西打开监听套接字。覆盖 `MUSELOOP_API_HOST`/`MUSELOOP_API_PORT` 的用户已经离开了包所记录的姿态，这一点会被点明为他们的决定。

### 技能白名单

两份白名单，每包一份，各自镜像 `scripts/sync_skills.py` 中 `SHIPPED_SKILLS` 的形状。两者都由构建脚本的 `--check` 模式强制。

**运维者包（`museloop`）：**

| 技能 | 是否纳入 | 原因 |
|---|---|---|
| `museloop-session-management` | 是 | 核心能力：启动会话、查状态、发指令、解阻塞、关闭。没有它这个包什么也做不了。 |
| `museloop-agent-routing` | 是 | 派活前选对 profile；外部客户端要派得合理就必需。 |
| `museloop-supervisor-protocols` | 是（**维护者可调**） | 见[下面的待定问题](#open-question-do-the-protocol-skills-belong-in-a-portable-package)。 |
| `museloop-worker-protocols` | 是（**维护者可调**） | 同一问题。 |
| `museloop-provider` | **否 —— 已移出** | 其理由（扩展 museloop 新 provider 是一等 agent 任务）仍成立，但它服务*贡献者*故事，不是运维者故事。按 #573 的拆分，它移入 `museloop-contributor` 而非被丢弃。 |
| `museloop-plugin` / `museloop-event-plugin` | **否 —— 已移出** | 同理：面向贡献者，因此移入 `museloop-contributor`。其名称仍未定（**M4**）。 |
| `museloop-memory`、`museloop-learning`、`museloop-workflow` | 否（待复议） | 有用，但会在投递路径被证明之前扩大界面。维护者可调。 |
| `skills/vendor/ext-apps/*` | **否** | Apache-2.0 随包内置内容，带有自身的 `NOTICE` 归属义务；在第二个包中再分发会成倍扩大归属面而无收益。 |
| `agui-author`、`museloop-mcp-apps`、`mcp-apps-builder` | 否 | 相邻特性，各有自己的消费方。 |

**贡献者包（`museloop-contributor`）：**

| 技能 | 是否纳入 | 原因 |
|---|---|---|
| `museloop-provider` | 是 | 编写新 provider 是贡献者 agent 被要求做的一等事项；该技能编码了 provider 契约，否则只能通过读 `providers/` 发现。 |
| `museloop-plugin` / `museloop-event-plugin` | 是，**名称待 M4** | 编写*事件*插件。按 **M4** 最终确定的名称打包，因为打包后文件夹名必须等于 frontmatter `name`。 |
| `museloop-contributing` | **有条件 —— 当前不存在** | 仅在 [#448](https://github.com/musey168/museloop/pull/448) 合并后落地（开着的草稿）。加入它只是改白名单；包已塑形好，除此之外无需改动。 |
| 其他全部 | 否 | 运维者技能属于 `museloop`；相邻特性与随包内置技能按与上相同的理由排除。 |

技能是**复制**进每个包，而非符号链接：§4.1 允许解析到插件根内的符号链接，但指向 `../../skills/` 的符号链接会逃逸，必须拒绝 —— 所以复制加 `--check` 漂移守卫是唯一的合规选项。`museloop-provider` 与 `museloop-plugin` 仍由 `scripts/sync_skills.py` 镜像进 wheel；包副本是第三份副本，漂移守卫是让这三份保持一致的东西。

#### 待定问题：协议类技能是否属于可移植包？

#573 明确询问 `museloop-supervisor-protocols` 与 `museloop-worker-protocols` 是可移植包内容，还是**运行时内部**内容。本设计不静默处理此事。双方论点：

- **支持纳入（当前默认）。** 运维者故事是“给运行中的舰队发消息”。一个启动 supervisor 然后给它派活的外部客户端，是*在扮演* supervisor 的对等方：它需要 `assign` / `handoff` / 空闲收件箱语义来把指令表述得让舰队正确执行，还需要回调/完成规则来判断 worker 是否真的做完了。没有这些，运维者能启动会话，却无法推理其生命周期。
- **反对纳入。** 这些协议由 museloop 自己在启动时注入 museloop 管理的终端（经运行时目录与 profile 提示），所以会话*内部的* agent 已经有它们了。再向外部客户端投递一遍是内容重复，更重要的是，它把可移植包耦合到 museloop 内部编排契约上，而该契约可以不经插件版本变更就改变。

**状态：维护者可调，默认纳入。** 构建脚本的按包白名单使其成为一行反转，设计的其他部分不依赖该答案。在此点明，好让评审 #573 的人看见该决策。

### `mcp.json` — 增量 2

仅随**运维者包**发布。

```json
{
  "$schema": "https://agent-plugins.org/schemas/1.0.0/mcp.schema.json",
  "mcpServers": {
    "museloop-ops": {
      "type": "stdio",
      "command": "uvx",
      "args": ["--from", "museloop==<synced version>", "museloop-ops-mcp-server"]
    }
  }
}
```

#### 为什么用 *ops* 服务器，而不是 `museloop-mcp-server`

这是被打包的界面，因为它是唯一**能够**从会话之外工作的，也因为 #573 的验收标准要求 `museloop-ops` 工具可调用。

`museloop-mcp-server` 是**会话内**服务器。`src/museloop/mcp_server/server.py` 从环境派生其身份：`_current_terminal_id()` 读取 `MUSELOOP_TERMINAL_ID`（第 64 行）并用 `_TERMINAL_ID_PATTERN` 校验 —— 8 个小写十六进制字符的 ID（第 69 行）。在编排路径上，未设置值是**致命的**，不是降级：

- 第 531 行 —— `raise ValueError("MUSELOOP_TERMINAL_ID not set - cannot identify the supervisor terminal ...")`
- 第 669 行 —— `raise ValueError("MUSELOOP_TERMINAL_ID not set - cannot determine sender")`
- 第 765 行 —— 当 `provider == "codex" and not _current_terminal_id()` 时，handoff 在创建任何终端之前快速失败

安装插件的外部客户端**没有终端身份** —— 它不是由 museloop 启动进 museloop 管理终端的 —— 所以那些工具在那里无法工作。打包 `museloop-mcp-server` 会发布一个工具首次调用即失败的 manifest。

`src/museloop/ops_mcp_server/server.py` 是会话之外的界面，其工具集正是 #573 的运维者故事（“安装 profile、启动会话、给运行中的舰队发消息”）：`list_profiles`、`get_profile_details`、`install_profile`、`launch_session`、`send_session_message`、`read_session_output`、`get_terminal_status`、`get_terminal_output`、`list_sessions`、`get_session_info`、`shutdown_session`。

**控制台脚本名。** `pyproject.toml` 第 94 行声明 `"museloop-ops-mcp-server" = "museloop.ops_mcp_server.server:main"`。因此被调用的入口点是 `museloop-ops-mcp-server` —— **不是** `museloop-ops-mcp`，后者只是模块内 `FastMCP` 实例的显示名。manifest 的服务器*键*是 `museloop-ops`；被调用的脚本是 `museloop-ops-mcp-server`。两者都必须恰好是这些字符串。

**“无新增服务端工作”仍然成立 —— 但理由与之前不同。** 主张不是会话内工具面恰好可达；而是**ops 服务器已存在、已通过 `FastMCP` 讲 stdio、并已有控制台脚本**，所以打包确实是唯一的工作。另外：**`museloop-mcp-server` 在没有终端 ID 时到底能否使用，是一个必须在它被任何打包之前解决的待定问题。** 目前答案看起来是“不能”，而本设计刻意不试图使之成为能。

#### 版本锁定

`args` 钉住确切的 PyPI 版本，而不是解析最新版：

- **拒绝 `--from museloop`（不锁版本）。** `uvx` 在首次运行时解析最新 PyPI 版本，于是插件声明的 `version` 与实际启动的服务器可能偏离 —— 装好的插件说一件事，运行中的工具是另一件事。
- **今天锁定可行。** `pyproject.toml` 声明 `name = "museloop"` 与 `version = "2.4.1"`，PyPI 最新发布也是 `2.4.1`（已发布版本包括 2.1.1、2.3.0、2.4.0、2.4.1）—— 仓库版本是真实可解析的 PyPI 版本，不是未发布版本。
- **锁由同一趟构建脚本写入，该趟同时从包元数据同步 `version`**，所以 manifest 版本与解析出的服务器永不可能分叉：单一真相来源、单次写入，漂移则 `--check` 失败。
- **拒绝 #573 提议的 `--from git+https://github.com/musey168/museloop.git@main`。** `@main` 是移动目标，有不锁 PyPI 名称的*同样*偏离问题，还额外要求安装机上有 `git` —— 多一个前置条件，相比版本锁定毫无收益。

构建脚本必须确认所锁版本确已发布后再写入；锁定一个 PyPI 尚未拥有的版本，会产生首次启动即因解析错误而失败的包。

#### 其他合规说明

- `command` 是**单个 token** `uvx`，其余全在 `args`（§7.2.1）。museloop 自己的 `utils/mcp_resolution.py::resolve_museloop_mcp_command` 产出控制台脚本路径或 `<python> -m ...`；两者都不跨外部客户端可移植，也无法在包里自带而不把 museloop 本身一起发布。
- 裸名解析使用平台可执行搜索，§7.2.1 允许 —— 但它明确警告*配置的* `PATH` 是否参与由客户端定义，且插件 “MUST NOT depend on that behavior”。由于包无法自带 `./bin/` 启动器，`PATH` 上的 `uvx` 是**文档化前置条件**（写在 `description` 与 `docs/agent-plugins.md` 中），而非 manifest 能保证的东西。
- 无 `env`、无 `headers`、无凭据（§7.2.1、§9.2）。
- `$schema` 版本必须等于 `plugin.json` 的，否则 §7.2.2.2 使 MCP 配置无效 —— 由构建脚本及其 `--check` 模式强制。

#### 已解决：`museloop-server` 未运行时的行为

#573 留下了“museloop API 服务器缺席时应给出清晰错误还是触发自启动”的开放问题。**它已经是清晰的错误，无需新增工作。**

`ops_mcp_server/server.py::_request_json` 把每次 API 调用包在 `try / except requests.RequestException` 中，并**返回** `(None, f"{operation} failed: {exc}")` 而非抛出。连接拒绝是 `requests.RequestException`，因此在此被捕获，以结构化工具级错误字符串呈现给调用方 agent，点名操作与底层原因 —— 不是 traceback、不是挂起、不是静默空结果。该模块中每个 `@mcp.tool()` 都经由该 helper。

**自启动被否决**，而不只是未实现。让插件启动的子进程在固定本地端口上拉起长驻 HTTP 服务器，会与包所记录的“仅本机、**服务器由用户控制**”姿态矛盾：由运维者决定 museloop 何时在监听，而安装时或首次调用时的守护进程启动剥夺了该决定。正确的补救是错误消息加上文档化的 `museloop-server` 前置条件。

## 可构建单元与依赖边

每个单元可独立构建、独立测试，并有明确的验收信号。边是硬依赖。

```mermaid
graph TD
    W1["W1 · constants + store<br/>AGENT_PLUGINS_DIR, AGENT_PLUGIN_DATA_DIR,<br/>InstalledPluginStore, install records"]
    W2["W2 · pinned schemas<br/>vendored 1.0.0 schemas, PIN.json,<br/>vendor script, make check"]
    W3["W3 · validator + containment<br/>validate_plugin, resolve_within_root,<br/>§4.1 ladder, findings"]
    W4["W4 · resolver<br/>path + git, --subdir, ref capture"]
    W5["W5 · installer + projection<br/>atomic publish, projection rebuild,<br/>collision policy, provenance"]
    W6["W6 · cross-provider delivery verification<br/>P10 per provider"]
    W7["W7 · CLI group<br/>museloop plugin add/list/remove/validate"]
    W8["W8 · API + web panel<br/>/plugins/*, PluginsPanel.tsx"]
    W9["W9 · museloop-as-plugin packages (two)<br/>agent-plugin/museloop/ + agent-plugin/museloop-contributor/,<br/>multi-package build script, make check, CI job"]
    W10["W10 · docs + naming migration<br/>docs/agent-plugins.md, banner, M1–M4"]
    W11["W11 · MCP mapping (Increment 2)<br/>map_mcp_config, expansion,<br/>transport matrix, mcp.json in W9"]

    W2 --> W3
    W1 --> W5
    W3 --> W5
    W4 --> W5
    W5 --> W6
    W5 --> W7
    W5 --> W8
    W7 --> W8
    W2 --> W9
    W7 --> W10
    W9 --> W10
    W3 --> W11
    W5 --> W11
    W9 --> W11
```

| 单元 | 主要文件 | 验收信号 |
|---|---|---|
| W1 | `constants.py`、`agent_plugins/store.py`、`models.py` | 存储能往返记录；`0o700`；`PLUGIN_DATA` 在模拟更新后存活 |
| W2 | `schemas/agent_plugins/1.0.0/*`、`scripts/vendor_agent_plugins_schemas.py`、`Makefile` | 同步时 `--check` 退出 0，漂移时退出 1；**P11** |
| W3 | `agent_plugins/validation.py`、`containment.py` | 合规语料库全绿；**P1、P2、P3、P7** |
| W4 | `agent_plugins/resolver.py` | 本地 + git + `--subdir` 暂存，记录 ref |
| W5 | `agent_plugins/installer.py`、`projection.py` | **P4、P5、P6、P8**（含确定性的插件 vs. 插件赢家、其稳定性条款，以及重建重新指派已投射技能赢家时发出的转换警告发现项）；悬空链接清扫被证明对启动安全 —— 一个在 `create_terminal` 并发时打断投射链接并断言终端仍能启动的测试 |
| W6 | `test/agent_plugins/test_delivery_*.py` | 全部七个 provider 的 **P10** |
| W7 | `cli/commands/agent_plugin.py`、`cli/main.py` | CLI 与 `museloop skills` 对等；`--json` 机器可读；活会话的 profile 引用投射技能时 `remove` 警告并要求确认，`--yes` 跳过 |
| W8 | `api/main.py`、`web/src/api.ts`、`PluginsPanel.tsx`、`App.tsx` | 面板列出插件 + 发现项；从 URL 添加的入口支持从 GitHub URL 安装；标签页最后追加；报告受影响会话/技能时面板在 DELETE 前确认 |
| W9 | `agent-plugin/museloop/**`、`agent-plugin/museloop-contributor/**`、`scripts/build_agent_plugin.py`、`Makefile`、`.github/workflows/ci.yml` | `museloop plugin validate` 对**两个**包都报告可加载、零致命项；多包漂移守卫全绿，并在**任一**包漂移时失败；每包技能白名单独立强制；`museloop` manifest 的 `description` 载有两个前置条件；`museloop-contributor` 在无 `museloop-contributing` 条目时可构建，并可通过一行白名单补上 |
| W10 | `docs/agent-plugins.md`、`docs/plugins.md`、`docs/skills.md`、`scripts/sync_skills.py` | 链接校验器全绿；M1–M4 已解决并记录；`docs/agent-plugins.md` 声明 `uv` 与 `127.0.0.1:9889` 上的 `museloop-server` 前置条件以及仅本机姿态 |
| W11 | `agent_plugins/mcp_mapping.py`、`agent-plugin/museloop/mcp.json` | **P9**；逐条目跳过发现项；传输矩阵；打包的服务器键为 `museloop-ops`，以锁定版本调用 `museloop-ops-mcp-server`，且 `museloop-ops` 工具可从外部客户端调用 |

W2、W4 与 W9 中与 schema 无关的脚手架可立即并行开始。W6 是增量 1 的集成闸门。W11 不得在 W5 合并前开始，否则增量边界会被侵蚀。

## 对 #573 验收标准的覆盖

#573 中的每条验收标准、本设计如何满足它，以及**它在哪个增量中关闭**。有两条横跨两个增量；它们先被点明，因为最容易误认为是增量 1 的工作。

| # | 验收标准（#573） | 由什么满足 | 单元 | 关闭于 |
|---|---|---|---|---|
| **AC1** | 已发布的 `museloop` 插件的 `plugin.json` + `mcp.json` 在 CI 中**每个 PR** 都对照规范 1.0.0 schema 通过校验 | [Schema 固定](#3-schema-pinning)（随包内置 1.0.0 schema + `PIN.json`）；[CI](#testing-strategy) —— `make check-agent-plugins-schemas` 与 `make check-agent-plugin` 作为既有 `.github/workflows/ci.yml` `Unit Tests` 作业的步骤，该作业已在拉取请求上运行 | W2、W9 | **横跨两者。** `plugin.json` 一半在增量 1 关闭。`mcp.json` 一半不可能早于增量 2 关闭，因为 museloop 的包在此之前不发布 `mcp.json` —— 被断言校验的那个文件尚不存在。 |
| **AC2** | `museloop` 插件在 **≥2 个兼容客户端**（Kiro powers + VS Code/Cursor/Copilot/Codex 之一）中端到端安装并工作：**`museloop-ops` 工具可调用**、**`museloop-session-management` 技能被发现** | 技能一半：[运维者包](#skill-allowlists)发布 `museloop-session-management`，由[投射](#7-skill-delivery-the-critical-seam)投递并由 **P10** 逐 provider 验证。工具一半：[`mcp.json`](#mcpjson--increment-2)，服务器键 `museloop-ops`，以锁定版本调用 `museloop-ops-mcp-server` | W9、W6 / W11 | ⚠️ **横跨两个增量 —— 单靠增量 1 并**不**关闭该 AC。**“`museloop-session-management` 技能被发现”在**增量 1**关闭。“`museloop-ops` 工具可调用”**需要增量 2**：增量 1 完全不发布 `mcp.json`，其检测路径记录 `mcp_present` 并给出“MCP 不支持”发现项，所以按构造，从该包调用不到任何工具。在增量 1 结束时报告 AC2 已满足是错的。 |
| **AC3** | 贡献者插件（`museloop-provider` + `museloop-plugin`，加上 #448 落地后的 `museloop-contributing`）以同样方式校验并安装 | [两个包，而非一个](#two-packages-not-one) —— `agent-plugin/museloop-contributor/` 有自己的白名单，由同一多包脚本与同一 CI 步骤构建与漂移检查，由同一 `museloop plugin add` 安装 | W9 | **增量 1。** 贡献者包仅含技能，在任何增量中都不发布 `mcp.json`。`museloop-contributing` **有条件依赖 #448**，该 PR 开着且仍是草稿 —— 包已塑形好，让该技能以一行白名单加入，而本设计不主张它已存在。`museloop-plugin` 的打包名称取决于 **M4**。 |
| **AC4** | `museloop plugin add` 安装规范示例插件：其技能被投递到某个 provider；故意无效的同级技能被跳过并报告（§7.1）；缺失 `skills/` 被容忍（§6.2）；致命的 `plugin.json` 违规在任何组件加载前拒绝插件（§5.2） | [校验器](#2-validator) + [故障隔离表](#failure-isolation-and-reporting)；**P7**（同级独立性）、**P6**（仅技能 / 位置缺失）、**P2**（致命性分类）、**P4**（拒绝时不发布任何东西）。上游 `agent-plugins-example` 包是[合规语料库](#testing-strategy)中的具名正向夹具 | W3、W5、W6 | **增量 1。** |
| **AC5** | 已安装插件可通过 **CLI 与 Web UI** 列出/移除；**从 GitHub URL 安装可用** | [CLI](#8-cli)（`museloop plugin add/list/remove/validate`）与 [API + Web 面板](#9-http-api-and-web-panel)。GitHub URL 安装是[解析器](#4-resolver)的 `git` 类型 —— `git clone --depth 1 [--branch <ref>]`，带 `--subdir` 寻址并记录解析出的提交 SHA —— 在 CLI 上呈现为 `museloop plugin add <git-url> [--ref] [--subdir]`，在面板上呈现为**从 URL 添加**入口（以 `git` 源发 `POST /plugins`）。`--subdir` 由 museloop 自己的包演练，它们位于本仓库的 `agent-plugin/<name>/`，所以 GitHub URL 路径是被 dogfood 的，而不只是被测试。`git` 类型从不初始化子模块 —— 明示的非行为（见[解析器](#4-resolver)），不是疏漏 —— 因此子模块内容永不进入暂存区，也无须在包含性下被推理 | W4、W7、W8 | **增量 1。** |
| **AC6** | 命名决策 —— 既有 museloop 事件插件 vs. Agent Plugins —— 被记录并在**任何公开界面发布之前**应用于文档 | **已满足。**[命名与命名空间](#naming-and-namespacing)记录 **M1 已决定 —— 选项 A，Agent 插件使用 `museloop plugin`**（@plauzy，2026-09-18），W10 应用它：`docs/plugins.md` 改题为 Event Plugins 并重写路线图承诺（+14/−4），`docs/agent-plugins.md` 与 `docs/skills.md` 使用带限定词的拼写，`test_naming_migration.py` 强制它，使文档无法回归。三处永久豁免以数据形式声明，用于裸 “plugin” 指称厂商自身产品之处。该条款是发布的前置条件，而它在界面仍受闸门约束的情况下被满足：尚无公开界面发布，将来发布时也以已决定的名称发布 | W10 | **增量 1**，且它**闸住** W7/W8 —— “在任何公开界面发布之前”意味着 M1 必须在 CLI 命令组或 Web 标签页合并之前解决，而不只是增量 1 结束前。 |
| **AC7** | 默认姿态不变：**仅本机 `museloop-server`**、**包数据中无凭据**、**安装时强制包含性（`./` 为根的路径）** | 仅本机：`SERVER_HOST` 默认 `127.0.0.1`（`constants.py` 第 348 行），[前置条件章节](#package-prerequisites-stated-in-the-manifest-and-the-docs)在 `description` 与 `docs/agent-plugins.md` 中重申姿态；无自启动（[已解决问题](#resolved-behavior-when-museloop-server-is-not-running)）。无凭据：§7.2.1/§9.2 警告级发现项，`services/secret_gate.py` 仍是唯一通路（[安全考量](#security-considerations)）。包含性：[`containment.py`](#5-containment) 与 §4.1 阶梯，由 **P3** 断言 | W3、W9、W10 / W11 | **增量 1** 覆盖包含性、仅本机声明、以及包数据中无凭据的姿态。`env`/`headers` 的凭据形状警告属增量 2，因为增量 1 不读取任何 `mcp.json` 字段。 |

本表意在两件事上不容错过：

1. **增量 1 合规且可发布，但它不能关闭 #573。** AC1（部分）与 AC2（实质部分）在增量 2 之前仍开着。增量边界是交付边界，不是议题关闭边界。
2. **AC3 无法仅靠本仓库完全关闭**，因为 `museloop-contributing` 依赖第三方 PR（#448）落地。本设计的义务是让那次到达成为无关紧要的事，这正是贡献者包的白名单是数据而非结构的原因。

## 安全考量

- **没有信任模型 —— 明说。** museloop 继承规范的推迟（**D2**），所以安装一个 Agent Plugin 等同于运行来自该来源的不可信内容。插件的技能变成注入各 agent 提示的指令，而其 MCP 服务器（增量 2）变成子进程。`museloop plugin add` 必须在安装时警告，`docs/agent-plugins.md` 必须在首屏声明这一点。这是本特性最重要的单条安全陈述。
- **提示注入面。** 插件技能内容流入 `build_skill_catalog()`，进而进入每个 agent 的系统提示。这并不新鲜 —— `extra_skill_dirs` 早已允许第三方技能内容 —— 但插件安装把它从一次刻意的设置编辑变成一条命令。投射来源凭据（`museloop plugin list`、面板标注）是缓解手段：运维者始终能看到某个技能由哪个插件贡献。
- **路径包含性**按 §4.1 以 realpath 解析而非词法检查强制，涵盖符号链接、junction 与 reparse point（**P3**）。
- **包数据中无密钥。** §7.2.1/§9.2 禁止在 `env` 与 `headers` 中放凭据；museloop 警告并指向 `services/secret_gate.py` / `museloop env`。
- **加载时不获取 schema**（§5.2）—— 固定字节加拒绝远程获取的 resolver（**P11**）。这也移除一条供应链向量：被攻陷的 schema 主机无法改变校验语义。
- **存储权限**：`AGENT_PLUGINS_DIR` 与 `AGENT_PLUGIN_DATA_DIR` 以 `0o700` 创建，与 `MUSELOOP_HOME_DIR` 的姿态一致，既有注释已为其在 `~/.aws` 之外的迁移位置给出理由。
- **增量 2 的子进程**继承 museloop 既有的 MCP 启动姿态；§9.1 允许客户端选择并净化基础环境，museloop 应净化而不是全盘继承。

## 性能考量

- 校验受插件自身文件数量限制；技能发现明确非递归（§7.1），所以不会遍历深树。
- 投射意味着**启动路径未变**。`build_skill_catalog()` 本就在每次终端创建时扫描 `_skill_search_dirs()`；投射链接只是给一个已在扫描的目录增加条目，不是新增扫描。
- 除 `git` 解析器的 clone（显式、由用户发起）外，安装时与启动时均无网络 I/O。
- 安装记录是每插件的小 JSON 文件，只被 `list`/面板/所有权路径读取 —— 绝不在终端创建热路径上。

## 依赖

**运行时** —— 无新增运行时依赖。`jsonschema>=4.25`（校验）与 `python-frontmatter`（技能解析）已在 `pyproject.toml` 中声明；`git` 仅对 `git` 来源类型作为外部二进制调用。

**开发** —— 无新增开发依赖。`hypothesis>=6.0` 已声明并已在 `test/services/agui/` 下用于 property 测试。

**外部规范** —— [Agent Plugins 1.0.0](https://agent-plugins.org/specification)（规范性）；[Agent Skills](https://agentskills.io/specification)（对 `SKILL.md` 规范性，经由 §7.1）；[Model Context Protocol](https://modelcontextprotocol.io/specification)（线上行为，增量 2）。`agent-plugins-example` 包中的 `migrate-agent-plugin` 技能是作者侧记录在案的迁移流程（**D4**）。

**涉及到的内部接缝** —— `constants.py`（新路径；`SERVER_HOST`/`SERVER_PORT`/`API_BASE_URL` 只读取、不修改）；`utils/skills.py`（选定设计下不变；回退设计会扩展 `_skill_search_dirs()`）；`utils/skill_injection.py`（被调用，不修改）；`services/install_service.py`（增量 1 中不变；增量 2 的 MCP 映射目标）；`ops_mcp_server/**`（**被打包，不修改** —— 既有 `museloop-ops-mcp-server` 控制台脚本与其 `_request_json` 错误契约原样使用）；`cli/main.py`（一处 `add_command`）；`api/main.py`（四个端点）；`web/src/App.tsx`（一个标签页，最后追加）；`scripts/sync_skills.py`（若 **M4** 推进则改白名单）；`Makefile`（两个新检查目标）；`.github/workflows/ci.yml`（既有 `Unit Tests` 作业中的两个步骤）。

**明确不触碰** —— `src/museloop/plugins/**`、`services/plugin_dispatch.py`、`museloop.plugins` 入口点组、`examples/plugins/**`（**D7**）；以及 `src/museloop/mcp_server/**`，它既不修改也不打包 —— 它的终端身份要求被记录在案，而不是被绕过。

---

## 评审 4 的决策

在关闭 haofeif 的复审
[5222539218](https://github.com/musey168/museloop/pull/584#pullrequestreview-5222539218)
与 gutosantos82 的文档发现
[5074181308](https://github.com/musey168/museloop/pull/584#pullrequestreview-5074181308)
期间做出的决策。记录在此，因为每一条都关闭了一个未来读者否则会重新开启的备选。

**按 provider 的工作目录投递（第 4 项）。** `PROVIDER_CWD_DELIVERY` 对 `ProviderType` 穷尽，并有测试断言这一点，所以新增 provider 无法静默继承某项策略。MCP 配置格式记录了工作目录键的 provider 以原生方式写入；其余得到 `/bin/sh` 包装（`cd -- "$1" && shift && exec "$@"`），在单一的 `apply_plugin_mcp_servers` 接缝应用，而不是在七个序列化器里 —— 一个调用点无法漂移，且作为上游它按构造先于 MiniMax 的绝对命令重写。没有 `/bin/sh` 的主机对每个 stdio 服务器产出 `mcp.cwd_unsupported`；放行该条目会从错误目录运行服务器，那正是缺陷本身。*已否决：* 隔离每个带 `cwd` 的服务器（映射器总会设置一个，那会在七个 provider 上丢光每个插件 stdio 服务器）；把 `cwd` 传给格式忽略它的客户端。

**文档 vs. 条目校验边界（第 3 项）。** `MappedMcpResult.valid` 意味着*文档可用*，逐条目失败从不清除它 —— 即使每个条目都失败。外层缺陷（`$schema`、未知顶层键、非对象 `mcpServers`）禁用 MCP；坏服务器条目被跳过，同级条目照常投递。实现方式是校验 `{**cfg, "mcpServers": {}}`，这之所以成立，只因为 schema 声明了 `required: ["$schema","mcpServers"]` 与 `additionalProperties: false`。远程语义住在代码里，因为 JSON Schema 的 `format: uri` 是注解而非断言：`http` 只接受回环（整个 `127.0.0.0/8`、`localhost`、`::1`），并拒绝 userinfo、fragment 与非 HTTP scheme。头名必须是 RFC 9110 token，值是可打印 ASCII 加 SP/HTAB —— obs-text 被拒绝，因为 RFC 9110 已弃用它且客户端不能可靠承载 —— 仅大小写不同的名字被拒绝而非被消解，因为它们是一个字段提供了两次。授权形状的*值*仍只警告，与规范一致。

**生命周期串行化（第 1 项）。** 第二把 advisory flock，`.state/.lifecycle.lock`，覆盖快照 → 发布 → 重建。它不能是 `_store_lock`：后者守护一次整存储写入且不可重入（`_write_back` 会获取它），所以在包含多次此类写入的操作期间持有它会造成死锁。**锁序是 lifecycle → store，绝不反向。** 锁在快照处开启而非 `install` 顶部，使受网络约束的 clone 与校验不被串行化。`PluginBusyError` 继承 `PluginInstallError`，API 把它映射为 **409**，优先于它原本会继承的 400/404。`sweep_dangling_projections` *非阻塞*取锁并返回 `DanglingSweep(swept, skipped_busy)`：列表操作不得排在安装之后，也不得报告一个它从未检查过的整洁存储。*接受的后果：* 每次并发生命周期调用最多占用一个默认执行器线程直至超时。*已否决：* 存储代计数器 —— 它缩窄检查→`rmtree` 窗口但不关闭它。

**嵌套内容与暂存副本（第 2 项）。** 技能校验遍历整棵树，因为复制模式投射会复制整棵树；嵌套链接逃逸、悬空目标、目录环与特殊文件各自只跳过该技能。仅应用于**嵌套**条目，因为 `os.walk` 总会下降它拿到的目录，且 §4.1 允许 `skills/<name>` 本身是根内的符号链接。副本在暂存目录中组装后改名就位，所以投射路径永远只持有完整的树 —— 此前树中途失败会留下一个无标记的 `SKILL.md`，之后每次重试都把它当作用户编写。**暂存放在 `SKILLS_DIR` 之外基于实测理由：** Kiro 自己展开 `skill://{SKILLS_DIR}/**/SKILL.md`，而发布的二进制链接了 `globset`（无前导点选项）与 `walkdir`（无隐藏条目过滤 —— 那在未链接的 `ignore` crate 里），所以位于 `SKILLS_DIR` *之下*的点号前缀暂存目录会被匹配，半复制完的技能可能被加载。向上挪一层暂存不花成本：`os.rename` 需要同一*文件系统*，而非同一目录。

**修正（T9）：暂存根从投射目标派生，而不是从 `MUSELOOP_HOME_DIR`。** 本段此前把它放在固定的 `MUSELOOP_HOME_DIR/.museloop-staging/`。那是本设计章节相对项目自身审计 §7.1 的陈旧，后者已反转该裁决 —— 代码跟随审计。`_staging_root`（`agent_plugins/projection.py:663-683`）返回实际被投射的技能目录的*同级*，这在两处承重。`os.rename` 需要同一*文件系统*，而非同一目录，所以目标目录的同级按构造就在目标的文件系统上，而固定的 `MUSELOOP_HOME_DIR` 会对任何位于其他挂载点的投射目标抛 `EXDEV`。而且从目标派生意味着重定向投射目标就重定向了暂存，无需有人记得去改第二个全局变量。上面“在 `SKILLS_DIR` 之外”的论证不受影响：两条发出的 glob 都以技能目录为根，所以同级目录在任何点号策略下、任何 Kiro 版本上都不会被任一 glob 匹配。

**文档修正。** `README.md` 曾声称 HTTP API 可用，而四个 `/plugins*` 路由与所有其他界面一样在同一闸门后返回 404。`CODEBASE.md` 的包图漏掉了 `agent_plugins/` 与顶层 `agent-plugin/`。`provenance.py` 作为死生产代码被移除（见上面的投射章节）。

**插件 MCP 服务器的自动授权（AC7）—— 已决定并实现，fail-closed。** 此前在此记录为*“仍未解决，且不归我们关闭”*：一项关于插件 MCP 服务器是否应扩大刻意受限角色的维护者策略决定。现已关闭。`resolve_allowed_tools` 对任何不是 `"*"` 的白名单追加 `@<server>`，所以一旦插件服务器并入 `profile.mcpServers`，一次无关的 `museloop plugin add` 就会静默扩大每个受管 agent —— 包括那些默认值存在的目的就是**拒绝**的角色。`supervisor` 是 `@museloop-mcp-server, fs_read, fs_list`，没有 `fs_write` 也没有 `execute_bash`，正是因为该席位必须委派；`reviewer` 按同一设计只读。把任意第三方工具自动授予这些列表，颠覆了它们声明的目的，所以 `grantable_server_names`（`agent_plugins/mcp_delivery.py:345`）现在**排除插件提供的服务器**。该规则刻意*不*按角色特例化：角色默认值已按名称枚举其信任的东西（`@museloop-mcp-server` 被显式列出），所以一个不出现在任何角色默认值中的插件，在某个 profile 点名它之前都是不可信的。给 `developer` 豁免会让边界取决于你选了哪个角色，而不是取决于被授权了什么。profile **自己声明**的服务器仍被授权，因为那是运维者写的。逃生口是点名它：`@plugin-tools`、匹配的 glob，或 `"*"`。*接受的代价：* 新安装的插件在被点名之前是惰性的 —— 这是可见的，因为运维者刚刚亲手跑了安装，而它所取代的扩大是静默的。

**该规则的第一版在安装路径上是空操作，而那是插件服务器唯一存在的路径（G0）。** 第一版通过逐条目的预展开标记来识别插件提供的服务器。但 `apply_plugin_mcp_servers` **会从它合并的每个条目剥掉该标记** —— 那是它的职责，标记绝不能到达 provider 配置文件 —— 所以先合并、*然后*才询问 helper 的 `install_agent`，问的是一个刚被合并删掉的见证。它对其中每一个都得到“这里没有插件服务器”，然后把它们全部授权，恰恰是该规则要阻止的行为。修复是 `delivered=` 参数：`McpDeliveryResult` 在剥离*之前*算出，因此是持久的答案，于是 `install_agent` 传它，它就是“哪些名称是插件提供的”的**权威**。条目标记检查**也被保留，而非被替换**，因为其他每个调用方传的都是自己加载的原始 profile，没有东西可投递。两个值得说明的后果：`delivered=` 在精神上不是可选的 —— 丢掉那一个参数就静默恢复自动授权；以及这种形状的规则需要一条演练*合并后*路径的测试，而不是手工构造的 profile，这正是 `test_no_auto_grant.py` 带有安装路径用例、参数丢失即失败的原因。

**仍未解决，且不归我们关闭。** AC6/M1 命名判断仍未签字。

## 需要维护者签字的决策

| ID | 决策 | 阻塞 | 状态 |
|---|---|---|---|
| **M1** | CLI 动词：Agent 插件用 `museloop plugin`（撤回 `docs/plugins.md` 中的事件插件路线图承诺）vs. `museloop agent-plugin` | W7、W8、W10 —— 每个用户可见界面 | **已决定：选项 A**（`museloop plugin`），@plauzy 2026-09-18。关闭需求 16.5 的前置条件；**不**开放界面 —— `MUSELOOP_AGENT_PLUGINS_ENABLED` 仍默认关闭，作为另一次变更。 |
| **M2** | museloop 的反向域名扩展命名空间 | 增量 1 中无（不实现命名空间）；阻塞任何未来的扩展数据 | 推迟；在读取或记录任何 `extensions` 成员前解决 |
| **M3** | `docs/plugins.md` 保留路径，改题为“Event Plugins”并加横幅 | W10 | 改题，不要重命名文件 |
| **M4** | 重命名技能 `museloop-plugin` → `museloop-event-plugin`，**并**在 `seed_default_skills()` 中加入退役步骤，使升级不会两个都留 | W10，**以及现在的 W9** —— 贡献者包打包的技能目录名必须等于 frontmatter `name`，且包自身名称（`museloop-contributor`）在该决策前是暂定的 | 重命名，并在同一变更中加入退役步骤 |

另有两项记录为**维护者可调而非阻塞**，因为设计不依赖它们的答案，且每项在构建脚本按包白名单中都是一行反转：

| 项 | 问题 | 当前默认 | 反转成本 |
|---|---|---|---|
| 协议技能的可移植性 | `museloop-supervisor-protocols` / `museloop-worker-protocols` 属于可移植运维者包，还是留在运行时内部？（#573 待定问题） | **纳入**，正反论点都记录在[待定问题](#open-question-do-the-protocol-skills-belong-in-a-portable-package)中 | 一行白名单 + 一次构建 |
| 可选运维者技能 | `museloop-memory`、`museloop-learning`、`museloop-workflow` 是否加入运维者包？ | **排除**，直到投递路径被证明 | 同上 |

#573 的其余待定问题在本设计中**被解决**而非留白：仓库内 vs. 专用仓库（仓库内，位于 `agent-plugin/` —— 见[偏离说明](#directory-name-divergence-from-573-deliberate)），以及 `museloop-server` 未运行时的行为（已是清晰错误；自启动被否决 —— 见[解决方案](#resolved-behavior-when-museloop-server-is-not-running)）。