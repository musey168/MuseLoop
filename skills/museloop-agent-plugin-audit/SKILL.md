---
name: museloop-agent-plugin-audit
description: 审计一个已有的 Agent Plugins 1.0.0 包 —— 把它的 plugin.json manifest 和 mcp.json 对照 museloop 内置的 schema 检查，并机械地检查它发布的每个 Agent Skill 是否符合 name 正则、64 字符 name 上限、目录名等于 name、1024 字符 description 上限和 500 行正文上限这五条规则，其中四条 museloop 的校验器只会警告。当用户说"审计这个 Agent Plugin"、"这个包合规吗"、"按 Agent Skills 的限制检查这些技能"、"museloop plugin validate 说能加载，真的没问题吗"、"对 skills/ 跑一遍 gate 1"时使用。它的校验脚本不需要安装 museloop，自己也不联网；第一次跑需要它的三个声明依赖可用。不适用于编写新的 Agent Plugin（用 museloop-agent-plugin-creator）。不适用于 museloop 事件插件，即那些响应 museloop-server 生命周期事件的 Python 包（用 museloop-event-plugin）。不适用于在迁移前审计客户端专属的 agent plugin（用 migrate-agent-plugin）。
---

# 审计一个 Agent Plugin

把一个已有的 Agent Plugins 1.0.0 包对照两样东西检查：内置的 manifest schema，
以及 Agent Skills 的限制。后半段是本技能存在的理由。**museloop 不强制下面五条技能规则里的
四条（name 正则、64 字符 name 上限、1024 字符 description 上限和 500 行正文上限）。
`museloop plugin validate` 只把它们报成警告，照样把技能加载进去。**

本技能审计的是已经符合 Agent Plugins 1.0.0 结构的包。它不是迁移前的评审，
那是 `migrate-agent-plugin` 的活。

## museloop 检查什么、不检查什么

museloop 的技能加载器（在 `museloop skills add`、技能目录和 `museloop plugin add` 后面）
只因为三件事跳过技能：

1. frontmatter 的 `name` 缺失或为空；
2. frontmatter 的 `description` 缺失或为空
   （`src/museloop/models/skill.py`）；
3. 目录名与 frontmatter 的 `name` 不一致
   （`src/museloop/utils/skills.py`）。

**违反 Agent Skills name 正则、64 字符 name 上限、1024 字符 description 上限或 500 行
正文上限的技能，它照样加载。**

`museloop plugin validate` 会把这四条各自报成一条 `WARNING`，用的码和本技能一样
（`skill.name_pattern`、`skill.name_length`、`skill.description_length`、
`skill.body_length`）。警告不会让包变得不可加载，退出码仍是 0，技能照样被加载和投递。
在 #1154 之前的 museloop 版本对它们什么都不报：#1153 的超限实验（任务 T3）观察到
一个 2000 字符的 description 和一个 600 行的正文时，结果是 `"loadable": true` 且
`"findings": []`。在临时目录里复现长度这一种：

```bash
W=$(mktemp -d); mkdir -p "$W/pkg/skills/long-desc"
printf '{"$schema":"https://agent-plugins.org/schemas/1.0.0/plugin.schema.json","name":"pkg"}' > "$W/pkg/plugin.json"
printf -- '---\nname: long-desc\ndescription: %s\n---\nbody\n' "$(printf 'x%.0s' $(seq 1 2000))" \
  > "$W/pkg/skills/long-desc/SKILL.md"
MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate --json "$W/pkg"   # loadable true, one skill.description_length warning, exit 0
rm -rf "$W"
```

所以一个通过了 `museloop plugin validate` 的包，并不能说明它符合 Agent Skills 限制：
去看它的警告。不要告诉别人 museloop 会拒绝超限的技能。本技能的校验器把这四条限制报成
`LIMIT` 类发现，会让它以 1 退出，不需要装 museloop，也能检查一个裸的 `skills/` 目录。

## 前人的做法：手写检查清单

审计 Agent Plugin 不是第一次有人做。`migrate-agent-plugin` 技能（museloop 以一致性测试
样本的形式收在 `test/agent_plugins/fixtures/canonical-example/` 下）随包带了
`references/validation-checklist.md`，靠**手工**覆盖命名：有一个复选框说 manifest 的
`name` "满足 v1 的长度和字符规则"，另一个说 frontmatter 的 `name` "与目录名和 Agent Skills
命名规则一致"。一共 30 个要人手动勾的框。**它既没提 1024 字符的 description 上限，
也没提 500 行的正文上限。** 本技能的增量在于：这些检查是机械的，而且覆盖了那两条限制。

## 五条技能规则

每个技能都会按全部五条检查。正文是指 frontmatter 结束的 `---` 之后、首尾空白已剥掉的文本；
整文件行数会量多。第 1 条的 name 正则是：

```text
^[a-z0-9]+(-[a-z0-9]+)*$
```

| # | 规则 | 限制 | `museloop plugin validate` 会怎么做 |
|---|---|---|---|
| 1 | name 正则 | 上面那个正则 | 警告，仍然加载 |
| 2 | name 长度 | 最多 64 个字符 | 警告，仍然加载 |
| 3 | 目录名等于 frontmatter 的 `name` | 完全相等 | 跳过该技能 |
| 4 | description 长度 | 最多 1024 个字符 | 警告，仍然加载 |
| 5 | 正文长度 | 最多 500 行 | 警告，仍然加载 |

完整的规则集、每个发现码和它的严重级别见 [references/rules.md](references/rules.md)。

## 两个校验器，结果分开报

本技能用两个校验器，并把它们的发现分开：museloop 自己的发现归在 `museloop.` 开头的码下，
绝不会和自带校验器的发现混在一起。

**1. 自带校验器 `scripts/validate_agent_plugin.py`。** 它是一个 Python 文件，带 PEP 723
块声明了 `jsonschema` 和 `pyyaml` 两个依赖（都 import 了），还 import 了 `referencing`
—— 也就是 `jsonschema` 用来解析 schema 引用的那个库。用 `uv run --script` 跑它。
**它不需要装 museloop，自己也不联网**：schema 引用只对着自带的两个 schema 解析，
任何其他获取都被拒绝。第一次跑需要它的三个声明依赖可用，也就是说需要一个已经缓存了这些
包的 uv 缓存，或者一个可达的包索引。它用本技能 `schemas/1.0.0/` 下自带的一份 schema 字节
校验 manifest，并且除非这些字节的哈希与 museloop 记在
`src/museloop/schemas/agent_plugins/1.0.0/PIN.json` 里的 sha256 一致，否则拒绝运行
（退出 2）。在 museloop 检出目录或已安装的 wheel 里运行时，它还会找到 museloop 的
`PIN.json`，两个 pin 对不上也拒绝运行。它从不取 schema：manifest 里的 `$schema` URL
是标识符，按字符串比较。

**2. museloop 自己的校验器 `museloop plugin validate --json`。** 这需要装 museloop，
并且需要把 `MUSELOOP_AGENT_PLUGINS_ENABLED` 设成一个真值。museloop 会把值剥掉空白、
转成小写，再和 `1`、`true`、`yes` 比较。自带校验器只在环境里已经设了这个变量时才跑它，
并在自己的输出行里给出结论。变量没设时它会说明情况并跳过这一步；它不会替你设。

**`MUSELOOP_AGENT_PLUGINS_ENABLED` 没设时，`museloop plugin validate` 退出码是 1，
在 stderr 打印一条拒绝信息，既没有 JSON 也没有一致性结论。** 这个退出码 1 说明不了
包的任何情况。

### 区分几种退出码 1 的情况

`museloop plugin validate --json` 在不止一种情况下会退出 1，所以**退出码不能用来区分，
能不能把 stdout 解析成 JSON 才可以。**

| 情况 | 退出码 | stdout |
|---|---|---|
| 门禁已设，包能加载 | 0 | JSON，`"loadable": true` |
| 门禁已设，出现 FATAL 发现 | 1 | JSON，`"loadable": false` |
| 门禁已设，路径不存在（实测） | 1 | JSON，`"loadable": false`，发现码 `plugin.root_invalid` |
| 门禁未设 | 1 | 没有内容；stderr 有一条拒绝信息 |

stdout 能解析，就读 `loadable` 和 `findings`。不能解析，你只知道这不是一份 FATAL 报告；
不要仅凭没有 JSON 就断定"门禁没设"。把你实际看到的 stderr 原文报出来。自带校验器正是
这么做的：门禁已设却没有 JSON 时，审计以退出 2 中止，并引用 stderr 的第一行。
超时没跑完的也一样。museloop 的 JSON 真的到达时，里面的每个发现都以
`museloop.<code>` 形式的 `WARNING` 报出，所以一个被 museloop 跳过的技能会改变审计的
退出码，尽管 museloop 仍然说包能加载。

### schema 校验不等于白名单比对

有些校验器检查 manifest 的方式是拿它的键和一个手写的允许键列表比对，或者把那个列表和
schema 的属性集比对。那不是对着 schema 校验：它会漏掉类型、`name` 正则、`$schema` 上的
`const`，以及 `author` 这类嵌套的封闭对象。自带校验器跑的是内置的 JSON Schema
（draft 2020-12），覆盖 manifest 和 `mcp.json`。你引用别的校验器时，说清楚它做的是哪一个。

## 定位脚本

校验器就在本技能自己的目录里，`scripts/validate_agent_plugin.py`。`load_skill` 返回的
文本里没有这个目录，所以把 `SCRIPT` 指向你手上有的那份：

```bash
# Seeded by `museloop init` (the skill as museloop installs it):
SCRIPT="${MUSELOOP_HOME_DIR:-$HOME/.museloop}/skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py"
# From a museloop checkout's repository root, or an installed Agent Plugin's package root:
SCRIPT=skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py
```

从别的目录（比如你自己的项目）干活时用第一个路径。先跑 `test -f "$SCRIPT"` 确认文件在：
脚本不在，不是审计结论。

## 跑审计

对着 Agent Plugin 根目录（一个放着 `plugin.json` 的目录）：

```bash
uv run --script "$SCRIPT" ./agent-plugin/museloop
```

要连 museloop 自己的结论一起看，把门禁内联写在同一条命令上：

```bash
MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run --script "$SCRIPT" ./agent-plugin/museloop
```

要检查一个不是包的技能目录，用 `--skills-dir`。这就是本仓库对 `skills/` 跑 gate 1 的模式：

```bash
uv run --script "$SCRIPT" --skills-dir skills/
```

**本仓库的 `skills/` 不是 Agent Plugin 根目录。** 它里面有一个 `skills/plugin.json`，
是没有 `$schema` 的空壳 manifest，所以位置参数形式会用一个 FATAL 发现拒绝它。
`--skills-dir` 把每个含 `SKILL.md` 的直接子目录当成一个技能，**其余一切都忽略**：
顶层那个 `plugin.json`，以及任何不含 `SKILL.md` 的子目录，比如 `skills/vendor/`。
每忽略一个都会打印一行 `ignored:`。它不读 manifest，所以这个模式下 manifest 检查不跑。

### 退出码

| 退出码 | 含义 |
|---|---|
| 0 | 没有高于参考级别的发现。 |
| 1 | 至少有一条发现：FATAL、SKIPPED、LIMIT 或 WARNING。 |
| 其他 | 审计本身失败了：参数不对、输入读不了或不存在、schema 字节哈希对不上 pin、或者崩了。它报出来的发现（如果有）不算结论。 |

退出码 2 的含义是"审计根本没发生"，既不是"发现了问题"也不是"干净"。脚本从不读 stdin。

## 读输出

每条发现占一行：级别、码、主体（方括号里）、消息。最后一行是汇总，给出各级别的数量和
退出码。

| 级别 | 会让包加载不了吗 | 含义 |
|---|---|---|
| `FATAL` | **会** | museloop 会拒绝整个包。几乎总是 manifest 的问题。 |
| `SKIPPED` | 不会 | museloop 会丢掉一个技能或 MCP，其余照常加载。 |
| `LIMIT` | 不会 | 违反 Agent Skills 限制。museloop 照样加载该技能；`museloop plugin validate` 对同一情况只报 `WARNING`。 |
| `WARNING` | 不会 | museloop 报了并且照样加载这个包，比如不认识的顶层 manifest 键。 |
| `ADVISORY` | 不会 | 给人判断用的输入。永远不影响退出码。 |

manifest 的检查镜像了 museloop 的两处容忍，所以结论和 museloop 一致：不认识的顶层键和
非对象的 `extensions` 都是 WARNING，并在 schema 校验之前被丢弃。其他任何 schema 违规，
包括 `author` 里的未知键，都是 FATAL。

### description 清单只是参考，而且只是一份清单

在包模式下，只要能读到 manifest，审计就会输出一条 `ADVISORY` 行 `manifest.description_listing`。
它把 manifest 里声明的 `description` 和会加载的技能名并排打印：被报成 `SKIPPED` 的技能
不在列表里。manifest 可能描述这个包并不发布的技能，而这里所有机械检查照样通过。
**审计不判断这两者是否对应。** 那是语义问题，得你自己读那一行来判断。
仅凭这条参考永远不会让审计的退出码变成非零。

## 分步操作

1. 设好 `SCRIPT`（见"定位脚本"），然后对着包根目录跑自带校验器。记下退出码。
2. 退出码是 2 时，修掉它打印的原因再跑一次。别的都不是结论。
3. 先读每一条 FATAL：这些不清掉，包就加载不了。
4. 读 SKIPPED：每一条都是 museloop 会悄悄丢掉的一个技能或 MCP 服务器。
   把发现的技能列表和这个包本来该发布的内容对一遍。
5. 读 LIMIT：把每个技能改到限制之内。
6. 读 ADVISORY 清单，自己判断 description 准不准。
7. 再跑一次，这次把 `MUSELOOP_AGENT_PLUGINS_ENABLED=1` 内联写上，把 museloop 的结论加上。
   两个校验器的结果分开报。每条 LIMIT 在那边也会以 `museloop.skill.*` 的 WARNING 出现：
   同一个问题，两个视角。

## 汇报审计结果时

- 引用命令和退出码。
- 原文引用汇总行。
- 说明每条发现是哪个校验器产生的。
- 只有在说 museloop 的结论时才用"能加载"，并且要说明 museloop 对那四条限制只是警告。
- 除非自带校验器跑过且退出码是 0 或 1 且没有 LIMIT 发现，否则不要说这个包符合
  Agent Skills 限制。

## 相关技能

- `museloop-agent-plugin-creator`：从空目录写出一个新的 Agent Plugin。
- `museloop-event-plugin`：museloop 事件插件，和 Agent Plugin 无关。
- `migrate-agent-plugin`：把已有的客户端专属 agent plugin 转成可移植的结构。
