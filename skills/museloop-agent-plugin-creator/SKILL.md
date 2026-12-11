---
name: museloop-agent-plugin-creator
description: 从一个空目录写出一个 Agent Plugins 1.0.0 包 —— 写 plugin.json manifest、铺 skills/ 目录、可选地加一个 mcp.json，再用 museloop 自己的校验器检查结果。当用户说"创建一个 Agent Plugin"、"搭一个 plugin.json"、"把这些技能打包成 Agent Plugin"、"manifest 需要哪些键"、"我的 plugin.json 为什么被拒"、"给我的包加个 mcp.json"时使用。文中给出的 manifest 约定来自 museloop 内置并锁版本的 schema 字节，也给出 museloop 的加载器不检查的 Agent Skills 限制。不适用于 museloop 事件插件（即那些响应 museloop-server 生命周期事件的 Python 包，用 museloop-event-plugin）。不适用于把已有的客户端专属 agent plugin 迁到可移植结构（用 migrate-agent-plugin）。不适用于按限制审计已有的 Agent Plugin 包（用 museloop-agent-plugin-audit）。
---

# 创建一个 Agent Plugin

带一个贡献者从空目录走到一个 museloop 自己的校验器判定可加载的 Agent Plugins 1.0.0 包。
下面每一条规则都读自 museloop 内置的 schema 字节，或者 museloop 的校验器代码，并且都标了出处，
你可以自己核对，而不必照单全收。

## 两件不相干的事共用 "plugin" 这个词

museloop 里有两套系统都用了这个词。永远不要不加限定地写它。

| 术语 | 是什么 | 在 museloop 里的位置 |
|---|---|---|
| **Agent Plugin** | 一个可移植的目录，里面是 Agent Skills，可选带 MCP 服务器，由 `plugin.json` manifest 描述 | `src/museloop/agent_plugins/`、`docs/agent-plugins.md` |
| **事件插件** | 一个跑在 `museloop-server` 里的 Python 包，响应生命周期事件 | `src/museloop/plugins/`、`docs/plugins.md` |
| **Agent Skill** | 一个放着 `SKILL.md` 的目录；Agent Plugin 发布的最小单元 | `skills/`、`docs/skills.md` |

本技能只讲第一行。事件插件请加载 `museloop-event-plugin`。要把已经为某个客户端写的
agent plugin 转成可移植结构，请加载 `migrate-agent-plugin`；本技能是从零开始。

## 最小可用包

一个 Agent Plugin 根目录只需要一个文件：

```text
my-package/
└── plugin.json
```

```json
{
  "$schema": "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json",
  "name": "my-package"
}
```

这个 manifest 就是完整的，其余都是可选的。要发布技能的包再加一个 `skills/` 目录：

```text
my-package/
├── plugin.json
├── mcp.json                 # optional
└── skills/                  # optional
    ├── first-skill/
    │   └── SKILL.md
    └── second-skill/
        ├── SKILL.md
        └── references/      # anything inside a skill directory is the skill's own business
            └── notes.md
```

## manifest 约定

权威来源是内置的 schema 文件
`src/museloop/schemas/agent_plugins/1.0.0/plugin.schema.json`。
下面提到的行号都是指这个文件里的行号。

### 必填键：只有 `$schema` 和 `name`

`"required": ["$schema", "name"]`（`:63`）。这两个键就是全部必填项。
只写它们的 manifest 是合法的。

- **`$schema`** 必须正好是
  `https://agent-plugins.org/schemas/1.0.0/plugin.schema.json` 这个字符串
  （`const`，`:8-11`）。它是标识符，不是下载地址；见下面的"内置字节"。
- **`name`** 是**1 到 64 个字符**的字符串（`minLength`、`maxLength`，`:14-15`），
  且要符合这个正则（`:16`）：

  ```text
  ^(?!.*(?:--|\.\.))[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$
  ```

  翻成大白话：小写 ASCII 字母、数字、`.` 和 `-`；开头和结尾必须是字母或数字；
  并且永远不能出现 `--` 或 `..`。

| `name` 取值 | 合法？ | 为什么 |
|---|---|---|
| `my-package` | 是 | |
| `tools.v2` | 是 | 名字里允许 `.` |
| `a` | 是 | 一个字符在 1-64 范围内 |
| `My-Package` | 否 | 有大写字母 |
| `-tools` | 否 | 以 `-` 开头 |
| `tools-` | 否 | 以 `-` 结尾 |
| `my--tools` | 否 | 含 `--` |
| `my..tools` | 否 | 含 `..` |
| `my_tools` | 否 | `_` 不在字符集里 |

### 可选键

schema 定义的其余键就这些（`:19-61`）：

| 键 | 类型 |
|---|---|
| `version` | 字符串 |
| `description` | 字符串 |
| `author` | 对象，只含 `name`、`email`、`url`，都是字符串；封闭（`:25-39`） |
| `homepage` | 字符串 |
| `repository` | 字符串 |
| `license` | 字符串 |
| `keywords` | 字符串数组 |
| `extensions` | 对象，每个成员都是对象，键用反向域名命名空间（`:55-61`） |

`description` 是自由文本。没有任何检查会确认它和你发布的技能对得上，所以你自己负责写准：
描述这个包**今天**包含什么，不要写你**打算**加什么。

### schema 是封闭的

`"additionalProperties": false`（`:64`），`author` 也是封闭的（`:38`）。任何超出上面那几组
的键都是 schema 违规。museloop 的校验器怎么报，取决于是哪个位置 —— 下面这些是实际跑出来的：

- **已定义对象里的未知键**，比如 `author.twitter`，是 **FATAL**（`manifest.invalid`）。
  这个包加载不了。
- **不认识的顶层键**是 museloop 校验器唯一容忍的地方
  （`src/museloop/agent_plugins/validation.py` 里的 `_apply_manifest_tolerances`）：
  一条 **WARNING**（`manifest.unknown_field`），该键被忽略，包照样能加载。
  一致性测试样本 `test/agent_plugins/fixtures/corpus/manifest-unknown-field/`
  记录的就是这个结果。
- **`extensions` 不是对象**同样是 WARNING 并被忽略。格式正确的 `extensions` 对象
  会在不校验内容的情况下被丢弃，因为 museloop 没有实现任何扩展命名空间。

不要依赖这个容忍。对 schema 来说未知键就是非法，别的合规客户端有权拒绝它。
客户端专属的数据请放进 `extensions`，用你自己控制的命名空间。

### schema 不要求的文件

**`README.md`、`CHANGELOG.md` 和 `LICENSE` 两个内置 schema 都没要求。**
`plugin.schema.json` 和 `mcp.schema.json` 里都没有提到它们。museloop 自己的包三个都带，
只是因为 museloop 的构建脚本会写它们（`scripts/build_agent_plugin.py` 里的
`render_readme`、`render_changelog` 和 `SHARED_FILES`）。加它们是因为你的读者需要，
不是因为校验需要。

## `skills/` 目录

- **它是可选的。** 没有 `skills/` 不是错误；这个包只是不带技能。
- **`skills/` 的每个直接子目录就是一个 Agent Skill，只有一层。** museloop 的发现逻辑
  （`validation.py` 里的 `_discover_skills`）只列 `skills/`，从不递归进孙目录去找技能。
  嵌在 `skills/group/my-skill/` 的技能不会被当成 `my-skill` 发现。
- 名字以 `.` 开头的子目录会被忽略。直接放在 `skills/` 下的散文件也会被忽略。
- 每个技能目录里必须有一个正好叫 `SKILL.md` 的普通文件，YAML frontmatter 里声明非空的
  `name` 和 `description`。
- **目录名必须等于 frontmatter 里的 `name`。** museloop 会检查这一点。
- **每个技能单独校验。** 坏掉的技能被报成 `SKIPPED`，它的兄弟照样加载。坏技能永远不会
  让整个包加载不了；坏 manifest 才会。

### museloop 的加载器不检查的 Agent Skills 限制

museloop 对技能的检查就三件事：`name` 非空、`description` 非空
（`src/museloop/models/skill.py`），以及目录名等于 `name`。它**不**强制下面这些
Agent Skills 限制，而 `museloop plugin validate` 对违反它们的技能只报 `WARNING`：

| 限制 | 取值 |
|---|---|
| 技能 `name` | 1-64 个字符，符合 `^[a-z0-9]+(-[a-z0-9]+)*$` |
| `description` | 最多 1024 个字符 |
| 正文 | 最多 500 行 |

**正文是指 frontmatter 结束的 `---` 之后的首尾空白已剥掉的文本。** 别用
`wc -l SKILL.md` 去量：那会把 frontmatter 和末尾空行算进去，量出来的数偏大，
会让你去删本来不用删的正文。

这三项都要直接量。这只需要 `pyyaml` 和标准库；先把 `SKILL` 设成你的技能目录：

```bash
SKILL=my-package/skills/first-skill
SKILL="$SKILL" uv run --with pyyaml python - <<'PY'
import os, pathlib, re, sys, yaml
d = pathlib.Path(os.environ["SKILL"])
text = (d / "SKILL.md").read_text(encoding="utf-8").strip()
# museloop's rule: after stripping the text, a delimiter is a line of three or more
# dashes starting at column 0. An indented '---' inside a value does not end it.
fm = re.compile(r"^-{3,}\s*$", re.M)
parts = fm.split(text, 2) if fm.match(text) else []
if len(parts) < 3:
    print("SKILL.md has no '---' ... '---' frontmatter block", file=sys.stderr); sys.exit(2)
meta = yaml.safe_load(parts[1]) or {}
missing = [k for k in ("name", "description") if not str(meta.get(k) or "").strip()]
if missing:
    print("frontmatter is missing or blank: " + ", ".join(missing), file=sys.stderr); sys.exit(2)
name, desc = str(meta["name"]).strip(), str(meta["description"]).strip()
body_lines = len(parts[2].strip().splitlines())
ok = (name == d.name and len(name) <= 64
      and re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name)
      and len(desc) <= 1024 and body_lines <= 500)
print(f"name={name} description_chars={len(desc)} body_lines={body_lines}")
sys.exit(0 if ok else 1)
PY
```

所有限制都满足时它以 0 退出，任何一项违规以 1 退出。量不了的 SKILL.md（没有 frontmatter，
或者 `name`、`description` 缺失或为空）会打印原因并以 2 退出，所以"量不了"永远不会被误认为
"超了限制"。和 museloop 一样，它在比较之前会剥掉 `name` 和 `description` 周围的空白。
要一次量整个包，加载 `museloop-agent-plugin-audit`，它自带的校验器会检查包里每个技能的
全部五条规则（name 正则、name 长度、目录名等于 `name`、description 长度、正文长度），
manifest 也一起查。

## 包里带 MCP 服务器时的 `mcp.json`

`mcp.json` 是可选的，放在 Agent Plugin 根目录，和 `plugin.json` 并排。它对应的内置 schema
是 `src/museloop/schemas/agent_plugins/1.0.0/mcp.schema.json`：

- 必填：`$schema`，正好是
  `https://agent-plugins.org/schemas/1.0.0/mcp.schema.json`，以及 `mcpServers`，
  一个以服务器名为键的对象。
- 顶层封闭，每个服务器条目也封闭。
- 每个服务器是三种形态之一：`stdio`（必须有 `type` 和 `command`；可选 `args`、`env`、
  `cwd`）、streamable HTTP 或 SSE（各需 `type` 和 `url`；可选 `headers`）。

最小的 stdio 示例：

```json
{
  "$schema": "https://agent-plugins.org/schemas/1.0.0/mcp.schema.json",
  "mcpServers": {
    "my-server": {
      "type": "stdio",
      "command": "my-server-binary",
      "args": ["--stdio"]
    }
  }
}
```

一份不可用的 `mcp.json` 只会禁用这个包的 MCP，别的都不影响：技能照样加载
（`validation.py` 里的 `_map_mcp`）。绝不要把凭据放进 `env` 或 `headers`；
包是会被到处拷贝的数据。

## 内置的 schema 字节：museloop 永远不联网取 schema

museloop 用的是内置在 `src/museloop/schemas/agent_plugins/1.0.0/` 下的 schema 文件，
它们的 sha256 哈希和上游 commit 记在同目录的 `PIN.json` 里。
**加载 Agent Plugin 时，它绝不会通过网络去取 schema。** 校验器的注册表钩子
（`validation.py` 里的 `_refuse_retrieval`）拒绝一切远程获取。所以：

- manifest 里的 `$schema` URL 是当字符串比对的。不会下载它。
- "合法"的含义由那些内置字节决定，不是由那个 URL 今天返回什么决定。
- 不要改内置文件或 `PIN.json` 来让一个包通过。
  `make check-agent-plugins-schemas` 失败说明内置字节变了。

## 用 museloop 的校验器检查包

`museloop plugin` 相关命令在发布门禁后面。**`MUSELOOP_AGENT_PLUGINS_ENABLED`
必须设成一个真值**：museloop 会把值剥掉空白并转成小写，再和 `1`、`true`、`yes` 比较，
所以 `TRUE` 和 ` yes ` 都能用（`src/museloop/agent_plugins/gate.py`）。
把它内联写在命令上，别 export 到 shell 里：

```bash
MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate ./my-package
```

**`MUSELOOP_AGENT_PLUGINS_ENABLED` 没设时，`museloop plugin validate` 退出码是 1，
在 stderr 打印一条拒绝信息，一个 JSON 都不输出，加了 `--json` 也没有。** 它根本没看你的包。
这个退出码 1 不是一致性结论，别据此判断包坏了。

要机器可读的报告，加 `--json`，同样把 `MUSELOOP_AGENT_PLUGINS_ENABLED` 内联写上：

```bash
MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate --json ./my-package
```

设了门禁之后，包能加载时命令退出 0，不能加载时退出 1。FATAL 发现仍然会打印 JSON 报告，
带 `"loadable": false`，然后才退出 1。所以脚本包住这条命令时，
**要靠 stdout 能不能解析成 JSON 来判断，不要看退出码** —— 门禁没设和出现 FATAL 时
退出码都是 1。

按严重级别读发现。文本输出用大写，JSON 报告用小写（`"severity": "fatal"`）。

| 级别 | 含义 |
|---|---|
| `FATAL` | 包加载不了。通常是 manifest 的问题。 |
| `SKIPPED` | 某个技能、`skills/` 目录或某个 MCP 服务器条目被丢弃；包的其余部分照样加载。 |
| `WARNING` | 报告出来了，但什么都没丢；包照样加载。 |

能加载的包仍然可能违反 Agent Skills 限制，因为校验器对这些只发警告。
每一条 `WARNING` 都要读，同时跑一下上面的度量脚本或者审计技能。

## 分步操作

1. **定名字。** 建目录之前先对着 manifest 的正则和 64 字符上限核对。
   目录用同一个字符串。
2. **写 `plugin.json`**，带上 `$schema` 和 `name`。`version`、`description`、`license`
   等可选键只在你打算一直维护准确时才加。
3. **加技能**，`skills/` 下每个技能一个目录，每个都有 `SKILL.md`，
   其 frontmatter 的 `name` 等于目录名。
4. **用上面那段脚本量每个技能**的三项限制。
5. **只有在包要带 MCP 服务器时才加 `mcp.json`。**
6. **校验**：`MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate --json ./my-package`。
   期望看到 `"loadable": true`。每一条发现都要读，包括 WARNING。
7. **用 `museloop-agent-plugin-audit` 审计**做好的包。

## 看着像成功其实是错的

- **门禁没设就去校验。** 退出码 1 且没有 JSON，看着像包坏了，其实是命令被拒绝了。
- **相信"未知键容忍"。** museloop 会在多一个顶层键的情况下加载包，只发 WARNING。
  schema 不允许这样。
- **把技能嵌套起来。** `skills/group/my-skill/` 不会被当成 `my-skill` 发现。
- **目录名和 frontmatter 的 `name` 不一致。** 技能被 `SKIPPED`，兄弟照样加载，
  包还是报可加载，所以漏掉的技能很容易被忽略。把报告出来的技能列表和你本来想发布的
  清单对一遍。
- **把 `loadable` 当成"符合 Agent Skills 限制"。** 它并不度量那些限制。
- **因为"校验需要"就加 README、CHANGELOG 或 LICENSE。** 不需要。

## 相关技能

- `museloop-agent-plugin-audit`：审计已有的 Agent Plugin 包，包括 museloop 加载器
  不检查的那些限制。
- `museloop-event-plugin`：museloop 事件插件，和 Agent Plugin 无关。
- `migrate-agent-plugin`：把已有的客户端专属 agent plugin 转成可移植结构。
