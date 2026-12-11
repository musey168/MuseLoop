---
title: "museloop 里的 Agent Plugins：现在有什么，以及在两个智能体 CLI 上的实战例子"
authors: [plauzy]
date: 2026-12-01
tags: [deep-dive]
description: "Agent Plugins 1.0.0 是什么、museloop 为它合并了什么，以及在同一台机器上给两个智能体 CLI 装同一套 skills 和 MCP server 的三方对比尝试及其局限。"
---

museloop 是给那些把好几个 AI 编程 CLI 当团队来用的工程师做的开源工具。每个智能体 CLI 都有自己的插件格式、skills 目录结构、hooks 和 MCP 设置，而且各自按自己的发版节奏变化。两个厂商的智能体要协作，得有人先手工把这条鸿沟架起来；以后哪个 CLI 一变，就得重做一遍。

我做 museloop，是因为我期待不同厂商的智能体互相校验，得出任何一个厂商的智能体单独得不到的结论。模型给自己的输出打分，[会评得太高](https://arxiv.org/abs/2410.21819)；写这几篇的时候，另一个模型家族的评审就抓出了起草模型说得信誓旦旦的几处论断。

这要三样东西同时到位：多样性，来自不同厂商的真实 CLI；能力，每个 CLI 用自己的登录态和工具、满负荷运行；标准化，同一套 skills 和 MCP servers 送达所有 CLI。museloop 提供了前两样。[Agent Plugins 1.0.0](https://agent-plugins.org/specification) 是第三样：一份开放的包，里面装着 skills 和 MCP server 设置，所有支持它的 CLI 都用同样的方式安装，厂商特有的部分用 [client extensions](https://agent-plugins.org/plugin-authors/client-extensions) 兜住。museloop 有它的一个[客户端实现](https://agent-plugins.org/client-implementers/implement-an-agent-plugins-client)，是我写的。[配套那篇](../2026-12-01-mcp-apps-ag-ui-agent-plugins/index.md)讲写它的时候踩了哪些坑，这篇讲怎么用。

{/* truncate */}

![museloop 作为人与真实 provider CLI 之间的 harness，三个协议中 Agent Plugins 被高亮标出](./d2-building-blocks-agent-plugins.svg)
*Agent Plugins 在其中的位置。本文里的图都是为此画的，不是截图。*

:::tip[TL;DR]

- 它是什么：一份装着 skills 和 MCP server 设置的包，在所有支持这个格式的智能体 CLI 上用同样的方式安装。
- 为什么重要：museloop 跑的是不同厂商的真实 CLI，各家用满自己的实力；一个包让支持它的 CLI 拿到同一套 skills。
- 怎么试：从 Claude Code 或 Codex 的 marketplace 装 museloop 的 `museloop` 包，或者设上 `MUSELOOP_AGENT_PLUGINS_ENABLED=1` 跑 `museloop plugin add`。
- 限制：默认关闭。museloop 检查的是磁盘上的文件，不是某个 CLI 真加载了它们。在我那台机器的计时测试里，四项测试中 museloop 那条路一次都没最快。

:::

## 为什么重要

### 给智能体的基础设施即代码

### 为什么在真实 CLI 进程上需要开放格式

museloop 用各 provider 的真实 CLI 和它们各自的登录态来跑，所以包必须落到对应 CLI 会读的文件里。规范没有定义 marketplace 格式，于是 museloop 从同一份包列表生成一份给 Claude Code 的目录、一份给 Codex 的目录。

### museloop 现在有什么

[#584](https://github.com/musey168/museloop/pull/584)（2026-09-20 合并，对应 issue [#573](https://github.com/musey168/museloop/issues/573)）加入了 `museloop plugin add`。按文档，Kiro CLI 和 OpenCode 在安装时拿到包的 MCP servers，Claude Code、Codex 以及另外八家是在每次启动时拿，Hermes 和测试用的 `mock_cli` provider 完全拿不到。我只测了 Kiro 那条路。

文档里说[museloop 自带的包](#museloop-自己的包)能装进任何实现了 Agent Plugins 1.0.0 的客户端；Kiro CLI 和 Claude Code 之外的支持情况是那个客户端自己的说法，museloop 不做验证。

### 看它跑起来

<video width="100%" controls loop muted playsInline preload="metadata" poster={replayPoster} aria-label="一段录下来的终端回放：museloop 2.5.5 从 PyPI 安装后，对 museloop main 6234f1f5 里的 museloop-agent-plugin-lifecycle 包做 validate、add、list、remove；每条命令退出码都是 0。">
  <source src={replayMp4} type="video/mp4" />
  一段录下来的终端回放：museloop 2.5.5 从 PyPI 安装后，对 museloop main 6234f1f5 里的 museloop-agent-plugin-lifecycle 包做 validate、add、list、remove；每条命令退出码都是 0。
</video>

*一段真实终端会话的回放（museloop 2.5.5，录于 2026-11-24）：validate、add、list、remove 一个包。输出是原样录下的。*

## 什么是包

![一个 Agent Plugins 包经由 museloop plugin add 进入 museloop 的 skill store；再由 museloop 把它的 MCP servers 交给对应的 provider CLI——具体在安装时还是启动时，取决于 provider](./package-path.svg)
*一个包怎么经由 `museloop plugin add` 到达多个 CLI。*

一个包就是一个目录：必须有 [`plugin.json`](https://agent-plugins.org/plugin-authors/manifest)，可以带 [`skills/` 下的 skills](https://agent-plugins.org/plugin-authors/skills)，也可以带一份[给 MCP servers 用的 `mcp.json`](https://agent-plugins.org/plugin-authors/mcp-servers)。客户端特有的数据放在 [client extensions](https://agent-plugins.org/plugin-authors/client-extensions) 里，其它客户端必须忽略它；规范源码在 [GitHub](https://github.com/agentplugins/agent-plugins-spec) 上。[规范](https://agent-plugins.org/specification)把 1.0.0 版本标为 Published；它的[客户端清单](https://agent-plugins.org/client-implementers/conformance)是非规范性的，项目的[一致性测试套件](https://github.com/agentplugins/agent-plugins-conformance)收集的是客户端支持情况，不是对整个客户端的认证。

museloop 只维护自己的记录，不是发认证。[`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md)里的一致性表格为 21 个清单项列了 28 行：21 项「已实现」，5 项「交由 provider CLI 处理」，1 项「未实现」，1 项「不适用」。那项「未实现」的内容是：跳过某个超出 [Agent Skills](https://agentskills.io/specification) 限制的 skill。

## museloop 自己的包

museloop 从自己的仓库发布四个包，其中包含写这几篇的那队智能体用过的 skills：

| 包 | Skills | Evals |
|---|---|---|
| [`museloop`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop)：运维一队智能体 | [`museloop-session-management`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-session-management/SKILL.md)、[`museloop-supervisor-protocols`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-supervisor-protocols/SKILL.md)、[`museloop-worker-protocols`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-worker-protocols/SKILL.md)、[`museloop-agent-routing`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/skills/museloop-agent-routing/SKILL.md)；另有 [`mcp.json`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop/mcp.json) 里的 `museloop-ops` MCP server | 无 |
| [`museloop-contributor`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-contributor)：开发 museloop 自己 | [`museloop-contributing`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-contributing/SKILL.md)、[`museloop-provider`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-provider/SKILL.md)、[`museloop-event-plugin`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-event-plugin/SKILL.md) | 无 |
| [`museloop-agent-plugin-lifecycle`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-agent-plugin-lifecycle)：制作并检查包 | [`museloop-agent-plugin-creator`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-creator/SKILL.md)、[`museloop-agent-plugin-audit`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-audit/SKILL.md) | [creator](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-creator/evals/evals.json)、[audit](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-audit/evals/evals.json) |
| [`museloop-ag-ui-builder`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-ag-ui-builder)：在 museloop 上做 [AG-UI](https://docs.ag-ui.com) 视图 | [`agui-author`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-ag-ui-builder/skills/agui-author/SKILL.md) | [agui-author](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-ag-ui-builder/skills/agui-author/evals/evals.json) |

museloop 用自己测安装路径：CI 任务 "Agent Plugins dog-food (shift-left recording)"（[`ci.yml`](https://github.com/musey168/museloop/blob/main/.github/workflows/ci.yml)）用 museloop 自己的命令安装 `museloop` 包，逐步断言，只有全部断言通过才录制。

![museloop 用自己的 museloop plugin 命令安装自己的 museloop 包，逐步断言](https://raw.githubusercontent.com/musey168/museloop/main/docs/media/agent-plugins-dogfood-demo.gif)
*提交在 `main` 上的这段自用录制（[`docs/media/agent-plugins-dogfood-demo.gif`](https://github.com/musey168/museloop/blob/main/docs/media/agent-plugins-dogfood-demo.gif)），说明见 [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md)；CI 会重跑录制脚本并上传产物，不会更新这个文件。*

## 先装一个包

### 路线 1：走客户端自带的 marketplace

命令照 [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md) 给的抄：这几条命令装的是 `museloop` 这个操作包；目录里另外单列了 `museloop-contributor`、`museloop-agent-plugin-lifecycle` 和 `museloop-ag-ui-builder`。`museloop` 包要求 PATH 上有 `uv`（它的 MCP server 通过 `uvx` 启动），并且 `http://127.0.0.1:9889` 上有跑着的 `museloop-server`。如果 museloop API 开了鉴权，启动这个包的客户端还要导出 `MUSELOOP_AUTH_LOCAL_TOKEN`；没开鉴权就不需要任何变量。安装本身不需要先装 museloop，用它的操作工具才需要。

在 Claude Code 里，把下面几条输到它的提示符上（是斜杠命令，不是 shell 命令；2026-12-03 更新：我用 Claude Code 2.1.335 跑的，安装时会问作用域，我选了 user 作用域）：

```text
/plugin marketplace add musey168/museloop
/plugin install museloop@museloop
```

Codex 则在 shell 里：

```bash
codex plugin marketplace add musey168/museloop
codex plugin add museloop@museloop
```

### 路线 2：走 museloop，实战例子里计时的那条路

这几条命令装的是 `museloop-agent-plugin-lifecycle`。`add` 会把包里每个 skill 投进 museloop 的 skill store，方式是符号链接或者复制。这个包的两个 skill 同时还是 museloop 的内置项，`museloop init` 和每次 `museloop-server` 启动都会把它们复制进 skill store，而已经存在的同名 skill 优先。任一环节跑过之后，`add` 会报这两个 skill 都是 `SKIPPED`，`list` 里也看不到它们被投影。

1. 安装 museloop：`uv tool install 'museloop[agui]==2.5.5'`。
2. 克隆 museloop 并给它一个新的空 home 目录，这样 `add` 才会投影出两个 skill。然后开着开关依次 validate、add、list：

```bash
git clone https://github.com/musey168/museloop.git && cd museloop
export MUSELOOP_HOME_DIR="$(mktemp -d)"
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate agent-plugin/museloop-agent-plugin-lifecycle
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin add agent-plugin/museloop-agent-plugin-lifecycle
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin list
```

3. 完事之后把包装卸掉。如果有活跃会话正在用它的某个 skill，`remove` 会把它列出来并先问一句：

```bash
env MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin remove museloop-agent-plugin-lifecycle
```

我在 2026-11-29 的 macOS arm64 上看到的（作者自述），用的是 museloop 2.5.5，所有 home 和 config 目录都指向临时文件夹，所以任何命令都碰不到真实的 museloop 服务端：没开开关时 `validate` 直接拒绝；开了之后 `validate` 报这个包可加载、带两个 skill，`add` 把两个都投了进去，`list` 显示版本 2.5.5，`remove`（带 `--yes` 运行；没有活跃会话时它不会提示）退出码 0，但在空数据库上记了一条 traceback。跑完 `museloop init` 之后，`add` 报两个 skill 都是 `SKIPPED`。

## 限制与安全

- 包里的 MCP server 要么是本地服务（以子进程方式跑，属于跑在你机器上的第三方代码），要么是远程 HTTP 端点（是一个会收到你请求的第三方服务）；两种都要评估。
- museloop 对插件没有实现信任模型、签名或来源校验。1.0.0 规范把 `env`（9.2）和 `headers`（7.2.1）的值称为「可见的包数据」，规定插件不得在其中嵌入凭证或其他密钥，也没有定义「可移植的凭证引用字段」（7.2.1）。
- `museloop plugin validate` 会检查三样东西：manifest 和 MCP 文件是否合乎仓库里钉住的 schema 字节（全程不联网）；每个 skill 的整棵目录树里有没有逃逸的符号链接；每条 MCP server 条目单独合不合规。Agent Skills 那四条约定的越界，它只报 warning，skill 照常加载。
- 它不能证明某个 CLI 真的加载了某个 skill，也证明不了 MCP server 真的起来了；一致性表格把「启动」和「连接」标成交由 provider CLI 处理。museloop 不读取的组件类型直接忽略；某个 skill 或 MCP 条目不合法时，它带着一条问题记录跳过这一项，其它同级项照常加载。
- 安装插件会把它的 MCP server 配进托管的配置档案，但不会把这些 server 的工具加进本来没点名的 `allowedTools` 列表；不过配置档案里写了 `"*"` 或者带 `@` 的 glob 命中时，这些工具照样放行。
- 如果你只在一台机器上用一个 CLI，用包比手工复制 skills 省的并不多。

## 一个实战例子

这些数字是作者自述，来自 2026-12-01（UTC）在我机器上的一次运行。测的是 museloop 自己的公开 `museloop` 包（4 个 skills 加 `museloop-ops` MCP server），版本是 `main` c9f2d25b，所以谁都能测同一个包。两个 CLI——Claude Code 2.1.333 和 Kiro CLI 3.8.0——各用三种方式装它。按中位耗时算，四项测试（全新安装、更新、移除、冲突）里 museloop 那条路一次都没最快。按 museloop 的文档，Claude Code 的做法是把包的 skills 注入提示词、把 MCP servers 在启动时装载，而不是落成磁盘文件；这次没有真的启动会话，所以这一路没被测到。

### 配置

方案 a 走各 CLI 文档里的步骤：Claude Code 那边是 [skills](https://code.claude.com/docs/en/skills) 和 [MCP](https://code.claude.com/docs/en/mcp)，Kiro 那边是 [skills](https://kiro.dev/docs/skills.md) 和 [MCP 配置](https://kiro.dev/docs/mcp/configuration.md)。Kiro 的 `mcp add` 需要登录，所以方案 a 按它文档里的做法去改 Kiro 的 `mcp.json` 文件。方案 b 是一个 18 行的 shell 脚本，负责整个包的安装或移除。方案 c 是先 `museloop plugin add`，再 `museloop install developer --provider kiro_cli`，并带上 `MUSELOOP_AGENT_PLUGINS_ENABLED=1`。

测试项有四个：全新安装、单个 skill 更新、移除，以及冲突——CLI 里已经有一个和包内 skill 同名的本地 skill、一条钉在 2.5.4 的 MCP 条目和一个手写的 Kiro agent。每个方案在每个测试项上按轮换顺序跑三遍（a b c c b a b a c），用的是 museloop 2.5.5 和 uv 0.13.9，同一台 macOS 机器（Apple M5，10 核），每个测试项开始时的一分钟负载均值在 11.4 到 14.2 之间。两个 CLI 都是真实二进制，没有登录。每次运行都用临时的 home、config 和 museloop 目录，脚本指纹校验的那些真实安装在运行前后完全一致。脚本是公开的：[`bench.sh`](https://github.com/musey168/museloop/tree/main/examples/agent-plugins/agent-plugins-bench)，sha256 以 `e258acff5f52` 开头。

### 结果

| 测试项 | 方案 | 中位耗时 毫秒（最小–最大） | 命令数 | 失败 | 新增/修改/删除的文件 | Claude Code 匹配 | Kiro 匹配 |
|---|---|---|---|---|---|---|---|
| 全新安装 | a | 277 (226–285) | 4 | 0 | 11/0/0 | 3/3 | 3/3 |
| 全新安装 | b | 537 (471–568) | 1 | 0 | 11/0/0 | 3/3 | 3/3 |
| 全新安装 | c | 441 (310–525) | 2 | 0 | 22/0/0 | 0/3 | 3/3 |
| 更新 | a | 10 (9–17) | 2 | 0 | 0/2/0 | 3/3 | 3/3 |
| 更新 | b | 533 (484–925) | 1 | 0 | 0/2/0 | 3/3 | 3/3 |
| 更新 | c | 186 (182–939) | 1 | 0 | 0/3/0 | 0/3 | 3/3 |
| 移除 | a | 253 (243–253) | 4 | 0 | 0/2/8 | 3/3 | 3/3 |
| 移除 | b | 258 (239–278) | 1 | 0 | 0/2/8 | 3/3 | 3/3 |
| 移除 | c | 457 (405–477) | 1 | 0 | 0/2/16 | 3/3 | 3/3 |
| 冲突 | a | 307 (209–316) | 4 | 1 | 6/3/0 | 0/3 | 0/3 |
| 冲突 | b | 533 (462–585) | 1 | 0 | 6/4/2 | 3/3 | 3/3 |
| 冲突 | c | 369 (320–415) | 2 | 1 | 17/0/0 | 0/3 | 0/3 |

### 这些跑下来说明了什么

- "Matches package" 是对磁盘上的文件做内容哈希校验，不能证明某个 CLI 真加载了这些 skills；在移除这一项上，匹配意味着没有留下任何包里的 skill。方案 c 在 Kiro 上拿到的 3/3，来自 `museloop install` 写进 `developer` agent 的 `skill://` glob。
- 三个方案在更新上干的活不一样：方案 a 只复制一个 skill，方案 b 把整个安装重跑一遍，方案 c 跑 `museloop plugin add --force`。
- 在冲突这一项里，`museloop plugin add` 退出码 0，跳过了撞名的 skill（`projection.preexisting_collision`），`museloop install` 也拒绝覆盖那个手写的 Kiro agent。方案 a 的 `claude mcp add` 退出码是 1，保留了那条 2.5.4 的条目；它的复制覆盖了本地 skill 的 `SKILL.md`，但本地 skill 的另一个文件还在，所以两个 CLI 都不匹配。方案 b 能匹配，是因为它把本地 skill 删掉了，`notes.md` 也在内。
- 移除之后，方案 a 和 b 各留下 3 个文件（MCP 设置），方案 c 留下 6 个（Kiro agent、它的副本和锁文件）。
- 早一轮跑（museloop 2.5.4、一个私有的 39 个 skill 的包、机器没那么忙）得到的是同样的方案 c 结果和冲突这一项上的拒绝；耗时不可比。

marketplace 那条路（路线 1）是第四条安装路径；我没测，所以表里没有它。

## 记录

我用 Kiro CLI 和它那套规格驱动的工作流开发 museloop。写这几篇的时候，我跑了一队 museloop 智能体：Claude Code 负责跑会话、起草和评审，Antigravity CLI 负责起草和打分，提交由 Kiro 完成。任务书我写，最终判断我做，每一处改动我都批过。

本文涉及的 issue 和 PR 状态截至 2026-12-01，之后会变。

### museloop 合并了什么

本文跟踪的八个 Agent Plugins PR 都已合并：

| PR | 合并日期 | Commit |
|---|---|---|
| [#584](https://github.com/musey168/museloop/pull/584) | 2026-09-20 | 156cf1ed |
| [#1200](https://github.com/musey168/museloop/pull/1200) | 2026-11-04 | 012d7d5e |
| [#1236](https://github.com/musey168/museloop/pull/1236) | 2026-11-06 | cba4f89c |
| [#1253](https://github.com/musey168/museloop/pull/1253) | 2026-11-09 | dd91e8a2 |
| [#1369](https://github.com/musey168/museloop/pull/1369) | 2026-11-17 | 58aea18b |
| [#1392](https://github.com/musey168/museloop/pull/1392) | 2026-11-20 | 40f31ef0 |
| [#1428](https://github.com/musey168/museloop/pull/1428)（[#1409](https://github.com/musey168/museloop/issues/1409)） | 2026-11-20 | 73012bbe |
| [#1454](https://github.com/musey168/museloop/pull/1454) | 2026-11-23 | 73253e38 |

#### 版本、开关与状态

[`agent-plugin/`](https://github.com/musey168/museloop/tree/main/agent-plugin) 下的四个包，在 `main` c9f2d25b 上都声明版本 2.5.5，在 v2.5.5（提交 d094b4ba）里是 2.5.3。museloop 的 v2.5.5 GitHub release 是 2026-11-24 04:47 UTC 发布的，PyPI 上的文件同一天上传。[#1392](https://github.com/musey168/museloop/pull/1392) 加了一个测试，让包的版本跟发布保持同步，发版流程会自动推进它们。

没有 `MUSELOOP_AGENT_PLUGINS_ENABLED` 时，`museloop plugin` 这组命令会直接报错，HTTP 路由返回 404，文档里把这个功能标成「已实现但未发布」。在 c9f2d25b 上，`museloop --help` 里还看不到 `plugin` 这个动词。转正和必需检查由维护者在 issue [#1393](https://github.com/musey168/museloop/issues/1393)（仍是开放状态）里决定；它们是从 [#1244](https://github.com/musey168/museloop/issues/1244) 挪过来的，CLI 的报错信息里还指着那个号。

文档里说 museloop 端到端验证过的客户端是 Kiro CLI 和 Claude Code。我没跑 OpenCode 和 Codex。

我给 museloop 提的 PR 都是用 Kiro CLI 做的；在 `main` c9f2d25b 上，我 62 个提交里有 50 个带 `Co-authored-by: Kiro Agent` 的尾注。

import replayMp4 from './agent-plugins-cli-replay-2.5.5.mp4';
import replayPoster from './agent-plugins-cli-replay-2.5.5-poster.jpg';
