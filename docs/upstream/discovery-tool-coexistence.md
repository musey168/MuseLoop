# 发现工具共存（第一版撰写稿）

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

**状态：第一版草稿**，按 tedswinyar 在 [issue #432](https://github.com/musey168/museloop/issues/432)（评论，2026-07-18T00:29:56Z）中的要求撰写。本文记录了针对 tedswinyar 提出的两个设计问题，klabulan 与 tedswinyar 之间讨论后各自落到了什么位置；尚未经 @anilkmr-a2z、@call-me-ram 或 @gutosantos82 审阅——在 #433 按此方向修订之前，已明确请他们提出反对意见或替代方案。请把本文当作那次审阅的起点，而不是已敲定的契约。

## 两种拓扑

museloop 现在有两种不同的方式让 agent 相互触达：

1. **主管层级**——`handoff`、`assign`、`send_message`。结构性的：worker 的 `caller_id` 记录了谁创建了它，`send_message` 用这个值（或显式的 `receiver_id`/assign 回调）来路由回复。这正是 museloop 的 `role`/`allowedTools` 体系以及内置的 `supervisor`/`developer`/`reviewer` 角色所围绕设计的形态。
2. **扁平对等层**——`group`、`list_siblings`、`update_metadata`（issue #432）。非层级的：任何设置了 `group` 的终端都可以发现并给任意**其他**共享该 group 前缀的终端发消息，过程中不经过任何主管。

这确实是能力不同、风险特征不同的两种能力。应该能够编排 worker 的配置（拓扑 1），并不自动意味着它应该能够看见并给任意对等终端发消息（拓扑 2），反之亦然。这正是把二者做成可分别授予的前提。

**两种拓扑在 `send_message` 中如何相遇。** 这些面向终端的 MCP 工具绑定到调用者在 assign/handoff 树中的位置：由 `MUSELOOP_TERMINAL_ID` 标识的终端可以对自身或它创建的终端执行 `delete_terminal` / `answer_user_prompt`；带显式 `receiver_id` 的 `send_message` 还可以指定调用者自己的创建者。对等流程则通过 `discovery` 授权保持可用：当调用者解析出的 `allowedTools` 含 `discovery`（或不受限制）时，`send_message` 还接受 `GET /terminals/{own}/siblings` 为该调用者返回的任何接收者，且范围取调用者可见的最大范围（完整自有 group，`cross_session=true`）。检查是在发送时做的精确成员判定，因此非兄弟节点、或此后已离开该 group 的终端会被拒绝。拥有 `@museloop-mcp-server` 但没有 `discovery` 的配置，无法给那些它发现不了的终端发消息——这正是本文主张的隔离方式。

## 选择性开启的标记

`list_siblings` 和 `update_metadata` 要求调用终端解析出的 `allowedTools`（或 `*`/不受限制）中含有一个新的 museloop 工具词汇 token：`discovery`。这是**叠加在其下**，而不是取代已有的 `@museloop-mcp-server` MCP 服务器级开关：

- `@museloop-mcp-server` 仍然控制 `museloop-mcp-server` 这个 MCP 进程是否会被接入 provider 的启动命令（通过配置自身的 `mcpServers` frontmatter 块）。没有它，`museloop-mcp-server` 的任何工具——包括 `list_siblings`/`update_metadata`——都无法触达，与今天一致。
- `discovery` 是专门针对这两个发现工具的第二道独立检查，在调用它们时求值（见下文「执行机制」）。一个配置可以有 `@museloop-mcp-server` 而没有 `discovery`（可编排、无对等发现——现有所有内置角色都是这个默认值）；原则上也可以只有 `discovery` 而没有其余编排能力，如果将来某种配置形态需要这样的话。

所有内置角色（`supervisor`、`developer`、`reviewer`、`workflow_scout`）默认都不授予 `discovery`。配置作者需显式把 `"discovery"` 加进 `allowedTools`：

```yaml
---
name: my_peer_aware_worker
role: developer
allowedTools: ["@builtin", "fs_*", "execute_bash", "web_fetch", "@museloop-mcp-server", "discovery"]
---
```

## 执行机制

museloop 现有的工具限制系统有两条执行路径：

- **原生、硬阻断**，用于 provider 内置工具（`execute_bash`、`fs_read` 等）——`get_disallowed_tools` 把 museloop 词汇 token 映射为具体的 provider 原生工具名（`Bash`、`Read` 等），再传给 provider 自己的 `--disallowedTools` 一类标志。该工具对模型而言确实不可用。
- **目前没有按单个 MCP 工具细分的机制。** `museloop-mcp-server` 是一个共享的 FastMCP 进程；每个接入它的配置都拿到同一份静态工具列表（`handoff`、`assign`、`send_message`、`list_siblings`、`update_metadata`、`load_skill`、`answer_user_prompt` 等）。当前并无按调用者过滤「该服务器的哪些工具可见」的机制。

要为 `discovery` 真正做到硬阻断——对缺少该标记的配置彻底把 `list_siblings`/`update_metadata` 从模型眼前隐藏——要么把发现能力拆成独立的 MCP 服务器（一个新的 `mcpServers` 条目，由配置自行选择接入，参照 `@museloop-mcp-server` 自身的工作方式），要么让 `get_disallowed_tools` 认识单个 MCP 工具名（例如 Claude Code 的 `mcp__museloop-mcp-server__list_siblings` 命名方式），并仅在支持禁用 MCP 工具的 provider 上生效。两者都是后续可行的方案；本次首版都未实现。

实际实现的替代方案是：**在工具处理器内部做运行时授权检查**（`mcp_server/server.py` 中的 `_require_discovery_marker`）。无论有无该标记，两个工具在 MCP 工具列表中依然可见，但缺少标记时调用任意一个都会返回结构化的 `{"success": False, "error": "..."}`，指出缺少 `discovery` 要求，而不是真的执行发现/写入操作。它在「工具仍被提供」的意义上是软的；在「没有标记调用就不可能成功」的意义上是硬的——模型无法辩解说服它通过。检查采用失败即拒绝（fail closed）：如果调用者自身的 `allowed_tools` 无法解析（网络错误、响应结构异常），发现权限被拒绝而非授予。

这与 museloop 自身在「provider 无法原生实现的能力约束」上的先例一致（见 kimi_cli/codex/antigravity_cli 的 `SOFT_ENFORCEMENT_PROVIDERS`，它们依赖提示词层面的安全约束而非 provider 原生阻断）——这是一个有记录、有意为之的取舍，不是疏忽；此处明确写出来，以便日后与那些机制一并重新评估。

## `group` 是组织手段，不是安全边界

与标记的讨论无关：`group` 前缀匹配、`discovery` 以及会话作用域（见下文）都是**组织性**手段，不是隔离性保证。在默认的 museloop 安装下（未启用鉴权、localhost 信任模型），worker 本来就有本地 shell 访问 museloop API 的能力——`group` 或 `discovery` 都不会改变这一点。想在 `group` 之上构建真正多租户边界的使用者，等于建立在一个 museloop 并不提供的假设之上。参见 docs/api.md 与 docs/tool-restrictions.md，那里已明确写出这一点。

## 会话作用域（第二个设计问题）

严格说这不是「共存」问题，而是在同一次讨论中一并解决，且由于它塑造了同一块功能表面，值得在此概述：`list_siblings` 默认按会话作用域限定（叠加在 group 前缀匹配之上的一层隐式、不可绕过的过滤，基于调用者自身的 `tmux_session`），服务器范围/跨会话的发现只能通过显式开启 `cross_session=true` 获得。这堵住了这样一类失败模式：两个互不相关的 museloop 会话若复用了同一个 `group` 前缀（命名冲突、复制粘贴的模板、碰巧共用的租户/项目 id），否则就会悄无声息地互相发现——促使人们把它作为硬性默认而非文档注意事项来处理的事件经过，见 issue #432 的评论串。

## 留给更广泛维护者审阅的开放问题

- `discovery` 是不是合适的词汇 token 名称？把它叠加在 `@museloop-mcp-server` 之下（而不是做成完全独立的 MCP 服务器）长期来看形态是否正确？还是说第二阶段应改为新增一个 `mcpServers` 条目以实现真正的硬阻断？
- `discovery` 是否应当成为某个内置角色默认值的一部分（例如未来的 `peer` 角色），还是像当前实现这样始终需要配置级别显式开启？
- 以运行时检查的软门禁作为永久机制是否可接受？还是说在广泛发布之前，值得先把原生的按单个 MCP 工具阻断（在 provider 支持的情况下）建起来？

本文实现了 klabulan 与 tedswinyar 在 issue #432 评论串中最终趋同的两项改动。它尚未获得另外三位被 @ 的维护者审阅或认可——他们的反对意见或替代方案仍然敞开，本文（以及实现它的代码）应被理解为提交给那次审阅的提案，而非最终决定。
