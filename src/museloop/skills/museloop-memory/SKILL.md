---
name: museloop-memory
description: 用 museloop 记忆存储、召回和遗忘需要长期保留的事实——用户偏好、项目约定、
  已经定下的决定和纠正，它们应当跨会话、跨助手保留。主动使用：提问之前先查记忆，
  并把任何值得记住的内容存下来。与 CLI 工具自带的原生记忆不是一回事。
---

# museloop 记忆

museloop 给每个助手一份共享的持久记忆。你在一个会话里存下的事实，之后一个新助手在另一个
会话里也能拿到——哪怕换了个 provider。用它，用户就不必重复交代。

下面是 museloop 的跨 provider 记忆工具（`memory_store`、`memory_recall`、
`memory_related`、`memory_forget`），由 museloop MCP server 提供。
只有服务端启动时 `memory.supersede.auto` 打开，`memory_restore` 才会暴露。
它们与 CLI 工具**自带的任何原生记忆**不是一回事。

## 作用域与类型

每条记忆都有一个**作用域**（在哪里生效）和一个**类型**（是什么性质的事实）。

| 作用域 | 生效范围 | 用来放 |
|-------|---------|---------|
| `project`（默认） | 本仓库 / 当前工作目录 | 约定、架构、构建规则 |
| `global` | 所有项目 | 用户身份、跨项目的长期偏好 |
| `federated` | 本机所有项目 | 与仓库无关、值得在所有工作里复用的经验（会拒绝凭据） |
| `session` | 仅本次运行 | 短命的任务上下文 |
| `agent` | 当前助手角色 | 角色相关的工作笔记 |

**类型：** `project`（默认）、`user`（用户是谁 / 偏好）、`feedback`
（纠正和工作方式指引）、`reference`（文档、工单、URL 的指向）。

## 召回——问用户之前先查记忆

任务开始时，以及每次你正要问用户一件他可能已经说过的事之前，先查记忆。

```
memory_recall(query="database widgets endpoint testing")
```

省略 `scope` 就是搜索全部作用域（结果按 session → project → global → agent → federated
的优先级排序）。知道去哪儿找的时候，用 `scope=` 或 `memory_type=` 过滤。召回是用来搜索
*自动注入内容之外*的信息（见下文）——已经摆在面前的内容不要重复召回。

用 `memory_related(key=..., scope=...)` 顺着一条已存记忆的活跃关系走一遍，不必载入完整记忆正文。
它返回简短的钩子和边缘元数据，最多跟两跳，也不会带出候选关系。
它显示的是已有的 human、compiler 和 authored content-link 边；
可选的 `memory.relationships.content_links` 设置只影响今后 authored-link 边的生成。

追加模式下，`memory_store` 的结果可能报告同 key 替换。用它给的那个带版本号的
`memory_restore(key=..., scope=..., version=...)` 提示。

## 存储——任何值得记住的东西，立刻存

学到耐用的东西就马上存，不要等到会话结束。**存结论，不存对话记录。**
每条记忆控制在 1–2 句。

碰到下面这些情况就存：
- **纠正** ——「不对，我们这里用 DynamoDB，不用 SQL。」→ 存下来，免得别的助手再犯同样的错。
- **定下的约定** ——「每个接口合并前必须有一个 pytest 测试。」
- **用户偏好** ——喜欢怎么做事、偏好哪些工具。
- **看不出来的项目约束** —— 从代码里推不出来的限制。

```
memory_store(
    content="Use DynamoDB for widgets-api; never SQL.",
    scope="project",
    memory_type="project",
    key="widgets-database",          # optional; auto-slugged from content if omitted
)
```

相同的 `key` + `scope` 是更新（就地覆盖），不是新增重复。

### 在所有项目间共享 —— `scope="federated"`

当一条经验既耐用**又不属于某个仓库**——某个库的坑、调试技巧、到处都成立的工具偏好——
就用 `scope="federated"` 存，让它跟着你进本机的每一个项目，而不只是这一个。

```
memory_store(
    content="tmux paste-buffer needs `-p` or multi-line input loses bracketed-paste framing.",
    scope="federated",
    memory_type="reference",
)
```

federated 记忆的**召回优先级最低**——同 key 的项目级事实永远优先——所以联邦化是安全的：
它只是加了一个兜底，不会覆盖这里的事实。要取消共享，用
`memory_forget(key=..., scope="federated")`。

- **绝不要联邦化密钥。** token、key 和口令在 federated 写入时会被**自动拒绝**——
  而且它们本来就会暴露给每个项目。凭据根本不该进记忆。
- **拿不准就用 `project`。** 只有你确信到处都能复用的内容才联邦化。

## 遗忘——删掉过时或被推翻的内容

```
memory_forget(key="widgets-database", scope="project")
```

当一条存下的事实过时了或本来就是错的，就用它。优先纠正（用同一个 key 重新存），
而不是把陈旧内容留在记忆里。

对于原生记忆，遗忘会删掉 museloop 托管的 topic 文件。对于 vault 支撑的记忆，
它删掉 museloop 生成的索引条目，vault 笔记本身留给操作者去 Obsidian 里改或删。
`memory_forget` 结果里的 `action` 是准的；它那个旧版的 `deleted` 布尔值表示
museloop 完成了遗忘操作，不代表 vault 文件被删除。`action` 报告 vault 取消索引时，看 `path`。

## 自动注入（本来就在发生）

启动时，museloop 会在本终端的第一条消息前面加一段 `<museloop-memory>`。
这条确定性注入路径按作用域优先级挑选记忆（先 `session`，再 `project`，再 `global`），
每个作用域有条数和字符数上限；它不是相关性搜索。别的需要用 `memory_recall`。

## 习惯

1. **先召回再提问。** 答案可能已经存着了。
2. **学到耐用的东西立刻存**——纠正、约定、偏好、约束。
3. **一条记忆一件事，1–2 句。** 是结论，不是聊天记录。
4. **选对作用域：** 全局通用 → `global`；本仓库 → `project`。
