# 0021. harness 是一层接口，Codex 只是第一个实现

## 背景

先前的规格把驱动能力直接写成 `internal/codex`：调度器、工作区和测试都默认只有一个
`codex app-server`。这能跑通，但有两个代价：

- 测试要跑完整闭环就必须起真 Codex，慢，而且受登录态与额度影响；
- 将来要换一个 harness，调度器与工作区逻辑会被迫跟着改。

Sortie 的做法可以对照：`internal/agent/agentcore/` 放多 agent 共用的运行时，
`internal/agent/{codex,claude,copilot}/` 每个 harness 一个适配器，
`internal/agent/agenttest/` 提供假 runtime 做契约测试。它没有一个大而全的插件系统，
但「引擎依赖接口、每个 harness 一个实现、假实现能跑测试」这三件事是清楚的。

## 决定

**在引擎与 Codex 之间加一层最小 harness 接口。P0 只实现 Codex，不接第二个 provider。**

接口只暴露引擎真正需要的东西：

| 能力 | 用途 |
|---|---|
| 起进程 / 关进程 | 常驻 harness 子进程的生命周期 |
| 开线程 | 为一张工单建立独立会话，返回线程 ID |
| 跑回合 | 发一条提示词，拿到结果、事件与用量 |
| 续跑 | 按线程 ID 接回上下文，并校验上下文确实还在 |
| 健康检查 | `musey doctor` 与崩溃恢复判断 harness 是否可用 |

实现放在 `internal/harness/codex`，包装现有的 app-server JSON-RPC 客户端；
调度器、工作区、验证链只 import `internal/harness`，不 import 具体实现。
组合根按配置 `harness: codex` 选实现，缺省就是 `codex`；未知名字拒绝启动并列出可用值。

**不做**：

- 不做第二个 provider，不做模型选择；
- 不做按角色、按项目切换 harness；
- 不做 harness 插件市场或动态加载；
- 不把 app-server 的 JSON-RPC 细节泄漏进接口。

## 后果

- 多一层间接，但换 harness 时只改组合根与一个新实现，不动调度主干。
- 测试可以用假 driver 跑「认领 → 工作区 → 回合 → 交接校验」整条闭环，不必每次起真 Codex。
- Codex driver 仍要用同一组契约测试对真 app-server 跑一遍，防止假 driver 通过、真实现不通过。
- P0 的 `runs` 表不新增 `harness` 列；只有一个实现时没有歧义，接第二个实现时再做迁移。

## 参考

- Sortie `internal/agent/agentcore/`、`internal/agent/{codex,claude,copilot}/`、
  `internal/agent/agenttest/`（只读形状）
- `docs/adr/0004-四条-sortie-缺点的应对.md`
- `docs/功能规格.md` 的 F45
