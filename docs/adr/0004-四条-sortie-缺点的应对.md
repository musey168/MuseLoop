# 0004. 四条 Sortie 缺点的应对

## 背景

选型时记录了 Sortie 的四个缺点。搬进自研版时必须逐条给出解法，
否则等于把坑一起抄过来。本 ADR 只写解法，证据在
`docs/research/选型答疑.md` 与 Sortie 参考仓库的代码行。

核查环境：Codex CLI `codex-cli 0.177.0`，协议 schema 由该二进制
`codex app-server generate-json-schema` 生成；实验在 `/tmp` 私有 `CODEX_HOME` 下做，未碰 `~/.codex`。

## 决定

### 缺点 1：app-server 把工作目录写进用户级 Codex 配置并标记可信项目

**根因（已实测）**：cwd 在 git 仓库内 + sandbox 为 `workspace-write` 或 `danger-full-access` 时，
app-server 会往 `$CODEX_HOME/config.toml` 写 `[projects."<仓库根>"] trust_level = "trusted"`；
cwd 不是 git 仓库则不写。可信状态决定项目级 `.codex/config.toml` 是否被采信——
一旦可信，其中声明的 MCP 服务器会被拉起（实测：TRUSTED + read-only 时 MCP 仍启动）。

**没有用户侧开关**：`codex app-server --ignore-user-config` 在 0.177.0 已被移除
（LoopForge `internal/runtime/provider_codex.go:49` 的注释就是这个）；
`ConfigToml` 109 个字段里没有任何「禁用自动信任」的键。

**解法（两步，已实测有效）**：

1. **私有 `CODEX_HOME`**，建在 workspace 内部
   （LoopForge `internal/runtime/provider_codex.go:66` + `internal/runner/daemon.go:1248-1273`
   的 `EnsureControlDirectory(workspace, "private-home", provider)`）。
   放 workspace 内的好处：删 workspace 即删配置，自动信任记录随之消失。
   实测隔离有效：私有 home 下 `codex doctor --json` 显示 `config.toml` 在私有路径、
   `mcp servers: 0`，用户 `~/.codex/config.toml` 完全不读。
2. **预置 `trust_level = "untrusted"`**，挡住项目级 MCP。实测自动信任不会覆盖它，
   项目 `.codex/config.toml` 的 MCP 服务器不启动。直接写私有 `config.toml` 最省。

**坑（必须处理）**：私有 home 会同时隔离掉 `~/.codex/AGENTS.md`、plugins、skills、
`hooks.json`、`auth.json`。**登录态 `auth.json` 要单独搬进去**，
否则 agent 起来就调不动模型（LoopForge 靠 `conversation_runner_login.go:26` 拷 `auth.json`）。
skills / AGENTS.md 按需搬或走 symlink。

另：app-server 的 `config/value/write` 的 `mergeStrategy` 只有 `replace` / `upsert`，
用 `replace` + `value: null` 删条目的语义未核实（实测把整个 config.toml 清空了），
**不要依赖它做删除**。

### 缺点 2：thread/resume 失败会静默开新线程

**根因**：这是 Sortie 适配器层的行为，不是 app-server 的行为。
app-server 对不存在的线程返回 JSON-RPC 错误 `-32600`、message
`no rollout found for thread id <id>`（实测）；Sortie 在
`internal/agent/codex/protocol.go:325-351` 把它包成 `errResumeRejected`，
`internal/agent/agentcore/continuity.go:78-101` 只打一条 warn 就开新线程，
`internal/agent/usage/spend.go:405-415` 还把历史计为 0，成本账上看不出上下文断了。

**解法**：

1. `thread/resume` 返回后校验 `len(result.thread.turns) > 0`。
   协议核实：`turns` 只在 `thread/resume` / `thread/fork` /
   `thread/read(includeTurns=true)` 时填充；`excludeTurns` 默认 false，不要置 true。
2. 按 message 前缀区分「线程不存在」与其它 `-32600`；后者直接失败，不降级。

合计约 10 行，全在 Codex adapter 内，不改协议。

### 缺点 3：改 `workspace.root` 重启会留孤儿目录

**根因**：Sortie 自己在 `docs/workflow-reference.md:445-468` 承认这个坑。
清理锚定在当前配置的 root（`internal/workspace/workspace.go:230` `ListWorkspaceKeys(root)`），
旧 root 永远不会被 consult；`workspace.retention_days` 的年龄兜底也救不了
（`internal/orchestrator/reconcile.go:887-905` 同样只扫当前 root）。
Sortie 给的唯一解法是手工迁移步骤。

**解法：记历史 root，启动时对每个 root 跑同一套 sweep。**

1. root 变更时把旧 root 写进库（一张 `workspace_roots(root TEXT PRIMARY KEY, retired_at)`）。
2. 启动时遍历「当前 root + 所有历史 root」，每个都跑一遍
   `ListWorkspaceKeys` + 终态查询 + 年龄 pass（复用同一份 sweep 逻辑）。

约 40-80 行，比 Sortie 的手工迁移强，因为不需要人参与。

**必须保留的两道闸**（防误删，照抄 Sortie）：

- 只删「目录名对应到已知 issue identifier 且该 issue 已终态」或「超过 `retention_days` 且有活动锚点」的；
  **无锚点一律保留**。
- tracker 读失败时年龄 pass 照跑（Sortie `internal/orchestrator/reconcile.go:1053-1059`）。

**坑**：活动锚点不要用目录 mtime（Sortie 明确拒绝，hook 与 agent 会改它）；
用「该工单最后一次 run 的完成时间」，再退一步用 `.museloop/handoff.json` 的 `pushed_at`。
删除不可逆，目录里可能有未推送的 commit——`before_remove` 钩子必须照走。

### 缺点 4：除 `ci_failure` 外，反应配置在热重载时不生效

**根因（已定位到行）**：热重载机制本身是好的（`internal/workflow/manager.go`：
fsnotify 监听、原子替换检测、失败保留 last-known-good）。
问题在 `internal/orchestrator/orchestrator.go:1057-1134` `handleTick`：
`CIFeedback` 每 tick 从 `cfg` 读（会热更），其余 reaction config 全是**构造时冻结**的 struct 字段。
配置侧的原因：`internal/config/config.go:763-770` 在解析阶段就把 `ci_failure`
从通用 `Reactions` map 里摘出来单独存进 `ServiceConfig.CIFeedback`。

**解法：现在选「改反应配置需重启」，但从第一天就按「运行时读取」组织代码。**

- 即：不要在构造时把 reaction 配置复制进 orchestrator 的 struct 字段，
  每次 reaction pass 从 `config` 指针读。约 20-40 行。
- 将来若要真热更，照抄 Sortie `internal/workflow/manager.go` 那套
  （fsnotify 监听父目录、原子替换检测、失败保留 last-known-good、每 tick 防御性重校验），
  **但不要抄 Sortie 把 `ci_failure` 单独摘出来的特例**——所有 reaction kind 走同一条路。

## 后果

- 这四条对策合计约 100-200 行，都在编排器与 Codex adapter 内，不动协议。
- 私有 `CODEX_HOME` 方案是本 ADR 里唯一有真实成本的一条：
  登录态、AGENTS.md、skills、hooks 都要显式搬或链，否则 agent 起来是「裸」的。
- 反应配置热重载现在不做，是显式取舍（改配置要重启看板），不是遗漏。

## 参考

- `docs/research/选型答疑.md`
- Sortie 参考仓库（`~/Desktop/museloop-ref/`）的 `internal/orchestrator/orchestrator.go`、
  `internal/config/config.go`、`internal/workflow/manager.go`、`internal/agent/codex/`
- LoopForge 参考仓库的 `internal/runtime/provider_codex.go`、`internal/runner/daemon.go`
