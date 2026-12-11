# 设置

> 本文为上游归档快照，记录旧版设置项说明；设置已迁移，统一 `settings.json` schema 以 `configuration.md` 为准，仅供追溯参考。

本文已迁移。统一 `settings.json` schema 见 [configuration.md](configuration.md)，vault 配置见 [Obsidian Vault](obsidian-vault.md)。

按需的记忆排序诊断见 [记忆解释](memory.md#on-demand-relevance-explain)。`memory.explain_enabled` 默认为 `true`，`MUSELOOP_MEMORY_EXPLAIN_ENABLED` 优先级更高。

`memory.parser.lenient` 默认为 `true`；见[原生主题可见性](memory.md#native-topic-visibility)。设为 `false` 可恢复旧解析行为，跳过没有规范条目标题的主题。

`memory.lifecycle.enabled` 默认为 `false`；见[取代生命周期](memory.md#supersedes-lifecycle-opt-in)。`MUSELOOP_MEMORY_LIFECYCLE_ENABLED` 覆盖文件内的嵌套值。

`memory.injection.clear_on_empty` 和 `memory.injection.v1_fixes` 默认为 `true`。用 `museloop config set` 把其中任一键设为 `false` 即可关闭对应的注入卫生行为。`memory.injection.write_project_files` 默认为 `false`；设为 `true` 可选择启用旧的 provider 记忆写入，写入终端工作目录下的项目文件。

`memory.injection.mode` 默认为 `v1`；设为 `v2` 启用按任务排序的首条消息笔记。`memory.injection.budget_chars` 是一个 JSON map，可接受键为 `claude_code`、`codex`、`kiro_cli` 和 `default`（默认值：Claude Code 和 Codex 3,000；Kiro CLI 2,000；其他 provider 用 `default`，2,400）；每个值须在 151–20,000 之间。`museloop config get` 返回完整的生效 map，包括已保存 map 中省略的 provider 的默认值。`memory.injection.pinned_rules` 是一个 JSON 列表，最多六条由运维者编写的单行规则（每条 300 字符），默认 `[]`。`memory.injection.lessons` 默认为 `false`；设为 `true` 可包含最多五行 agent 反馈。`memory.learning_enabled=true` 也会打开 lessons。map 和列表都需向 `museloop config set` 传入 JSON 值。这四个 v2 设置从设置文件读取，不通过环境变量覆盖。

从 `v1` 升级到 `v2` 时，provider 记忆集成会从项目文件中移除已有的 museloop 托管的块，即便 `memory.injection.write_project_files=true` 也一样。受 tracked 的文件可能在 `git status` 中显示为改动或删除；v2 不写入新的项目文件块。

`memory.ranking.default_sort` 默认为 `recency`；设为 `bm25` 可让查询召回改用 BM25 优先的结果。无查询的列举仍按 recency 排序。

`memory.relationships.content_links` 默认为 `false`；设为 `true` 可选择启用未来的存储与修复操作，从手写的记忆链接生成关系。`MUSELOOP_MEMORY_RELATIONSHIPS_CONTENT_LINKS` 覆盖文件内的值。关闭不会清除已有的边，`memory_related` 仍会显示任何已存在的人工、编译器或内容链接边；见[类型化关系](memory.md#typed-relationships)。

`memory.supersede.auto` 默认为 `false`；设为 `true` 可在 append 模式下报告同键替换，并附带版本锁定的撤销提示。环境变量覆盖：`MUSELOOP_MEMORY_SUPERSEDE_AUTO`。见[自动取代与撤销](memory.md#automatic-supersede-and-undo)。

`memory.non_accessing_inspection` 默认为 `true`；见[运维检查](memory.md#non-accessing-operator-inspection)。`MUSELOOP_MEMORY_NON_ACCESSING_INSPECTION` 覆盖文件内的值。
