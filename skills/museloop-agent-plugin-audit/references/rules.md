# 规则与发现码

`scripts/validate_agent_plugin.py` 做的每一项检查，连同它的发现码和严重级别。
严重级别按顺序是：`FATAL`（包加载不了）、`SKIPPED`（某个技能或 MCP 被丢弃，其余照常加载）、
`LIMIT`（museloop 不强制的 Agent Skills 限制）、`WARNING`（museloop 报了并且照样加载这个包）、
`ADVISORY`（给人判断用的输入；永远不影响退出码）。

"museloop" 这一列说明 museloop 自己的校验器会不会报同样的情况。"警告"表示
`museloop plugin validate` 会用同一个码把它报成 `WARNING`，并且照样加载该技能。

## schema 字节

这几项会让审计以退出码 2 中止而不是产生发现 —— 在不认识的 schema 字节上运行的校验器
没有结论可报。

| 情况 | 影响 |
|---|---|
| `schemas/1.0.0/` 下少了某个内置 schema 文件 | 退出 2 |
| 某个内置 schema 文件的哈希和 pin 里的 sha256 对不上 | 退出 2 |
| 脚本往上找到了 museloop 的 `PIN.json`，而里面记的哈希不同 | 退出 2 |
| 找到了 museloop 的 `PIN.json` 但读不出来 | 退出 2 |

pin 住的值是脚本里的 `PINNED_SHA256` 常量。它们等于
`src/museloop/schemas/agent_plugins/1.0.0/PIN.json` 里的 `sha256` 条目。

## Manifest（`plugin.json`），仅包模式

| 码 | 严重级别 | museloop | 条件 |
|---|---|---|---|
| `manifest.missing` | FATAL | 是 | 包根目录下没有 `plugin.json` |
| `manifest.invalid_json` | FATAL | 是 | 不是 UTF-8、不是 JSON，或读不出来 |
| `manifest.not_an_object` | FATAL | 是 | 文档不是 JSON 对象 |
| `manifest.schema_missing` | FATAL | 是 | 没有 `$schema` 键 |
| `manifest.schema_unsupported` | FATAL | 是 | `$schema` 不是 1.0.0 的 `plugin.schema.json` 标识符 |
| `manifest.unknown_field` | WARNING | 是 | schema 属性之外的顶层键；按 museloop 的做法忽略 |
| `manifest.extensions_not_object` | WARNING | 是 | `extensions` 不是对象；按 museloop 的做法忽略 |
| `manifest.invalid` | FATAL | 是 | 其他任何违反内置 schema 的情况：`name` 缺失、`name` 不符合正则或不在 1-64 范围内、类型不对、`author` 里有未知键 |
| `manifest.description_listing` | ADVISORY | 否 | 只要读到了 manifest 就会输出：把声明的 `description` 和会加载的技能名并排打印（被 SKIPPED 的技能不在列表里） |

`manifest.description_listing` 把两样东西并排放。它不判断两者是否对应，
任何输入都不会改变它的严重级别。

## `mcp.json`，仅包模式

| 码 | 严重级别 | museloop | 条件 |
|---|---|---|---|
| `mcp.invalid_json` | SKIPPED | 是 | 不是 UTF-8、不是 JSON，或读不出来；museloop 禁用 MCP 并加载技能 |
| `mcp.invalid` | SKIPPED | 是 | 违反内置的 `mcp.schema.json` |

没有 `mcp.json` 不是发现。

## 技能发现，仅包模式

发现逻辑镜像 museloop 的顶层检查，顺序也一样：`skills/` 的直接子目录，不递归；
名字以 `.` 开头的子目录被忽略；解析后跑出包根目录的子目录被跳过；直接放在 `skills/` 下的
普通文件被忽略；通过符号链接解析后跑出根目录的 `SKILL.md` 被跳过；缺少 `SKILL.md` 被跳过。
没有 `skills/` 不是发现。

**没有镜像的部分：** museloop 还会遍历技能内部的每个条目，嵌套符号链接跑出根目录、
悬空或成环时跳过该技能。自带的遍历没有重复这一段。设了
`MUSELOOP_AGENT_PLUGINS_ENABLED` 时，museloop 自己的发现会被报出来（见下面的"museloop 的
结论"），所以这类技能仍然会改变退出码；门禁没设时则检测不到。

| 码 | 严重级别 | museloop | 条件 |
|---|---|---|---|
| `skills.not_a_directory` | SKIPPED | 是 | `skills` 存在但不是目录 |
| `skill.escapes_root` | SKIPPED | 是 | 该子目录或它的 `SKILL.md` 解析后跑出包根目录 |
| `skill.missing_skill_md` | SKIPPED | 是 | 该子目录没有 `SKILL.md` |

在 `--skills-dir` 模式下，不含 `SKILL.md` 的子目录不是发现：它会被打印成 `ignored:`。
目录顶层的 `plugin.json` 也是。

## 每个技能，两种模式都适用

| 码 | 严重级别 | museloop | 条件 |
|---|---|---|---|
| `skill.unparseable` | SKIPPED | 是 | 没有 `---` frontmatter、frontmatter 没闭合、YAML 非法，或 frontmatter 不是一个映射 |
| `skill.blank_field` | SKIPPED | 是 | `name` 或 `description` 缺失或为空 |
| `skill.folder_name` | SKIPPED | 是 | 目录名与 frontmatter 的 `name` 不一致 |
| `skill.name_pattern` | LIMIT | 警告 | `name` 不符合下面的 Agent Skills 正则 |
| `skill.name_length` | LIMIT | 警告 | `name` 超过 64 个字符 |
| `skill.description_length` | LIMIT | 警告 | `description` 超过 1024 个字符 |
| `skill.body_length` | LIMIT | 警告 | 正文（frontmatter 结束的 `---` 之后、首尾剥掉空白）超过 500 行 |

Agent Skills 的 name 正则是：

```text
^[a-z0-9]+(-[a-z0-9]+)*$
```

它比 manifest 的 `name` 正则更严 —— 后者还允许 `.`。

## museloop 的结论，仅包模式

只有在 `MUSELOOP_AGENT_PLUGINS_ENABLED` 已经设成 `1`、`true` 或 `yes`
（剥空白、转小写之后）并且 `PATH` 上有 `museloop` 可执行文件时才跑。

| 码 | 严重级别 | 条件 |
|---|---|---|
| `museloop.<code>` | WARNING | museloop 的 JSON 里每条发现对应一条，级别照 museloop 自己的级别写；消息里会标出那个级别。LIMIT 类发现在这里以 `museloop.skill.<limit>` 再次出现 |
| `museloop.not_loadable` | FATAL | `museloop plugin validate --json` 打印的 JSON 里 `loadable` 不是 `true` |

这条命令以解析后的绝对路径作为包根目录运行，超时 120 秒
（`MUSELOOP_VALIDATE_TIMEOUT_SECONDS`）。门禁已设但它没打印 JSON，或者没在超时时间内跑完，
审计就以退出码 2 中止；没有 JSON 时会引用 stderr 的第一行。它不去猜原因。
