---
title: "我让一队智能体写一篇关于智能体队伍工具的文章。坏在哪，看这里。"
authors: [plauzy]
tags: [deep-dive, mcp]
date: 2026-12-01
description: "AI 起草了几天之后，AI 评审建议直接放行两篇关于 museloop 的平淡文章。要修好它们，就得按 museloop 设计的用法去用 AI：让它当起草者和核对者，中间留一道人工关卡。"
---

[museloop](https://github.com/musey168/museloop) 是一个开源工具，给那些同时跑好几个 AI 编程 CLI 的工程师用。我花了几天时间，让一队 AI 智能体替它写出两篇文章，最后一版平淡得很。我用 museloop 跑一个循环：不同厂商的 AI 智能体起草，换一个模型家族来核对，CI 从最便宜的检查一路跑到最贵的，最后由人在一道关卡前做决定。那个人改的每一处，都该变成下一个智能体起步时就带着的一条规则。最后把这两篇文章修好的，正是这个循环。museloop 给这个循环补上了三个开放协议，写这两篇文章时一个都没用上。AG-UI 让人能在浏览器里回答 Claude Code 的权限提示；MCP Apps 让人看见这队智能体在干什么；Agent Plugins 让每个支持它的智能体 CLI 拿到同一套 skills。下一步我想把这些协议用到机器人队伍上。

对最后那一版，PR 上有一轮独立 AI 评审（Kiro Crew）[没挑出还开着的问题，建议放行](https://github.com/musey168/museloop/pull/1531#issuecomment-7182042443)。没人问过这篇东西有没有人想读。

修好它们的办法，是按 museloop 设计的方式用这些智能体：来自不同厂商的智能体，一个起草，一个核对。剩下的就等我。

{/* truncate */}

:::tip[TL;DR]

- 回报：museloop 为之设计的那条循环，就是修好这两篇文章的东西；见[回报](#回报museloop-造出-museloop)。
- 最先坏掉的地方：一轮 AI 评审建议放行 AI 起草的、关于 museloop 的平淡文章。
- museloop 补上了什么：三个开放协议。AG-UI 是 museloop 向人发问的方式，MCP Apps 展示这队智能体在干什么，Agent Plugins 规定每个智能体知道什么。三个默认都关着。
- 还能往哪走：同一套协议，用在共享的多租户服务器和机器人队伍上。

:::

## 出了什么问题

我打开渲染好的页面。有一行写着["状态以 2026-11-26 检查为准"](https://github.com/musey168/museloop/blob/79d4ca154d8c5f752e27af39ffdb9844b294a898/docusaurus/blog/2026-11-29-mcp-apps-ag-ui-agent-plugins/index.md#L62)。那是 17 行状态里的一行，这批状态带着七个不同的日期，每一行都是某一轮修改盖上去的。给 Agent Plugins 规范补链接时，又翻出我们自己写的一句话，说那份规范["没有定义一致性测试套件"](https://github.com/musey168/museloop/blob/79d4ca154d8c5f752e27af39ffdb9844b294a898/docusaurus/blog/2026-11-29-agent-plugins-in-museloop/index.md#L51)；而这个项目从九月起就[有一个](https://github.com/agentplugins/agent-plugins-conformance)。分开统计的话，两篇文章给我自己的提交数报了两个不同的数：一篇 50，另一篇 56。两个都没错，只是对应的历史时间点不同。

我判断这活儿不够好，给主管发了一条消息，这一队智能体就全部停住了：不许提交，不许推送。没有任何一个智能体自己把这个问题提出来。

再多花些模型时间也修不好。每轮都是让 AI 重写一篇更好的文章，回来的是同一篇文章，只是含糊其辞的地方更多了。等于我一直靠 AI 替我写文章。

![用 AI 写作的两种方式。左边：每收到一条评审意见就让一个模型重写，产出始终平淡。右边：人定意图、守住关卡，museloop 的主管把起草、核对、反驳和冷读分派给不同的智能体](./d1-crutch-vs-crux.svg)
*左边：前几轮的做法。右边：下面要讲的角色。这一版用的是两个模型家族的起草者和评审者。本文里的图是照着它画的，不是录屏。*

## 五个角色，以及它们为什么有效

这些角色都不新鲜。交叉核对、先接住作者本人的输入、一个专门唱反调的评审、一个带着新鲜眼睛的读者、一个由人做决定的点，这些在评审和多智能体编排里都是常规做法，每一个都在回应一个已知的短板。给自家输出打分的模型，给分总是偏高（[自我偏好偏差](https://arxiv.org/abs/2410.21819)）。AI 的建议会把写作拉向千篇一律的默认值（[Agarwal、Naaman 与 Vashistha，CHI 2025](https://arxiv.org/abs/2409.11360)）。被人打断的人只能靠加快手速来跟上节奏，代价是压力更大（[Mark、Gudith 与 Klocke，CHI 2008](https://dl.acm.org/doi/10.1145/1357054.1357072)），所以人的注意力花在一道关卡上最划算，而不是摊到每一步。museloop 的一队智能体里，每个角色就是一个席位。museloop 没有为这件事做功能，这些都是现成的零件，排好队而已。

![museloop 作为人与真实 provider CLI 之间的 harness，插进了三块东西：Agent Plugins 管智能体知道什么，MCP Apps 管这队智能体在干什么，AG-UI 管人什么时候做决定](./d2-building-blocks.svg)
*三个协议各自回答的问题。三个默认都关着。*

### 交叉核对：第二个模型家族查第一个

museloop 把不同厂商的 CLI 放在同一个主管下并排跑，各自用各自的登录和工具，这样一个模型家族起草的说法，就能由另一个家族的工作智能体来核对。这一版里，两个模型家族的起草者照着一份共同的事实文件写，评审者在合并之前给草稿打分。

帮助最大的是最没劲的那一步：把事实一次性收齐。所有活的事实（issue 状态、发布版本、提交数）都在动笔前写进同一个文件，起草者只管写。按这一队智能体自己日志里的时间戳，下一轮从简报到合并草稿花了大约 15 分钟。

### 人的输入排在最前

作者的材料和决定排在任何起草之前。在 museloop 里，这一点在运行时的形态就是：运行停下来等人。Claude Code 智能体撞上权限提示时，museloop 把它变成一次[AG-UI 中断](https://github.com/musey168/museloop/pull/1107)：浏览器里出现一张卡片，人点批准或拒绝，museloop 才把答案敲进 CLI 自己的对话框。

目前只有 Claude Code 的权限提示能做到端到端；提问框和计划框还不是中断，而且有个还开着的 issue（[#405](https://github.com/musey168/museloop/issues/405)）提醒说，工作智能体的回调仍然可能替人回答。想让某次运行去问作者一句话，还是得让主管知道该问。

### 一个唱反调的评审

在 museloop 的一队智能体里，一个专职挑刺的评审就是一个工作配置档案，只带一条指令：找出这份草稿哪里不对，不要重写。museloop 没有专门的「对手」功能，但它能强制「不要重写」：带 [`reviewer` 角色](https://github.com/musey168/museloop/blob/main/docs/tool-restrictions.md#built-in-roles)的配置档案只拿到只读工具，在 Claude Code、Kiro CLI 和 Copilot CLI 上，CLI 本身就会拒绝被禁掉的工具。在 Codex 和 Antigravity 上，这个限制只能靠系统提示词写一句。评审是独立的 CLI 进程，可能跑在别家厂商的模型上，它的回答以消息形式回到主管那里。

### 一个冷读的读者

看过起草过程的读者会在不知不觉中把空白补上。museloop 的工作智能体是一个全新的 CLI，看不到起草时的对话：它拿到自己的配置档案、skills、museloop 注入的记忆，以及交给它的那条消息。把渲染好的文章丢给它，问它哪里只能靠猜。它仍然是个模型，只能算读者的替身。

### 一道人工关卡

品味是唯一没有席位能填的角色，museloop 也提供不了。它能做的是把决定都收到一道关卡前，让人只在真需要决定时才被打断。我喊停之后，智能体们遵守了那条指令，在我开口之前什么都没推。

### 我怎么知道它变好了

把关口的人还得有个尺子，否则「更好」就变成谁最后评的说了算。于是每一轮修改都跟已关闭的 #1531 草稿盲打分对照：三个评审者分布在两个模型家族，一个在一个家族、两个在另一个家族，用同一张九维评分表给两版打分，评分表跟[这个博客的另一篇](../2026-11-09-dark-factory-with-museloop/index.md)校准过。新版本要拿到三票里的两票，而且在证据、准确性、可信度三项上不能掉分。这些分数是模型判断，不是真值。定下来的是流程，所以每一轮都是一个可以保留、也可以扔掉的步骤。有一轮以三比零判这篇更好，结果还是在准确性上没过，栽在几处说法上，我随后改了。

## 底下那层：museloop 今天实际做了什么

### AG-UI：把权限提示变成一次中断

[AG-UI](https://docs.ag-ui.com)（[规范和 SDK](https://github.com/ag-ui-protocol/ag-ui)）是一个开放协议，规定智能体怎么跟前端说话。museloop 从 `museloop-server` 端出两个 AG-UI 界面：一条播报这队智能体动态的持续流，和一个掌管中断、接收答案的运行平面。两者都遵循 AG-UI 1.0，都能通过官方客户端的事件校验器。除非设了 `MUSELOOP_AGUI_ENABLED`，或者开了 MCP Apps，否则它们都是关的。配置了鉴权时，回答提示需要 `museloop:write`；没配置鉴权（默认）时，任何能连到本地端口的调用方都能回答。

![一次权限提示的路径：tmux 面板里的 CLI 停在提示上；museloop 的审批桥在运行平面上发起一次 AG-UI 中断；museloop Dojo 或运维面板显示一张审批卡片；批准或拒绝以恢复的形式回传；museloop 把答案敲进 CLI 自己的对话框](./prompt-path.svg)
*一次权限提示走完的全程，后面几节会展开讲。*

![AG-UI Dojo 的 museloop Tool Approval 页面：用户问有没有东西在等，一张 Claude Code 权限请求卡片带着批准和拒绝出现，用户选了批准，卡片随即消失](./approve.gif)
*[AG-UI Dojo](https://dojo.ag-ui.com) 里的一张审批卡片：Claude Code 权限请求出现，选了批准，卡片消失。出自「记录」一节里列出的那个 AG-UI PR。*

<video width="100%" controls loop muted playsInline preload="metadata" poster={dashboardPoster} aria-label="对着一个私有的 museloop 2.5.5 服务端的 museloop 运维面板，终端用的是 mock_cli：生成式 UI 卡片陆续到达，一次 assign 调用在会话时间线里展开，一个注入到 mock_cli 面板的审批被批准，并显示为已送达。">
  <source src={dashboardMp4} type="video/mp4" />
  对着一个私有的 museloop 2.5.5 服务端的 museloop 运维面板，终端用的是 mock_cli：生成式 UI 卡片陆续到达，一次 assign 调用在会话时间线里展开，一个注入到 mock_cli 面板的审批被批准，并显示为已送达。
</video>

*用 `mock_cli` 终端的运维面板：生成式 UI 卡片到达，一次 assign 在会话时间线里展开，一个注入的审批被批准。细节见「记录」。*

CLI 接受不了的回答，在敲任何东西之前就被拒掉，因为往一个正在运行的对话框里敲下的按键收不回来。对 Claude Code 提示回答「edit」就是这样被拒的；我没有在任何 provider 上验证过 edit。

有多少东西能传到 AG-UI，取决于 museloop 怎么启动各个 CLI：

| provider | museloop 的默认启动方式 | 配置档案能把提示带回来吗？ |
|---|---|---|
| Kiro CLI | `--trust-all-tools` | 不能 |
| Antigravity CLI | `--dangerously-skip-permissions` | 不能；`permissionMode` 没有被读取 |
| Claude Code | `--dangerously-skip-permissions` | 能，用 `permissionMode` |

在 `--trust-all-tools` 下，Kiro CLI 从不为工具审批停下，museloop 自己回答它启动时那一个同意对话框。Antigravity 的这个参数跳过工具审批，但跳不过工作区信任对话框，museloop 在启动时用同样的方式接受掉。Claude Code 的卡片提供批准和拒绝，所以「Try it」用的就是它。

### MCP Apps：装在 MCP 宿主里的一队智能体

[MCP Apps](https://modelcontextprotocol.io/extensions/apps)（[SEP-1865](https://github.com/modelcontextprotocol/modelcontextprotocol/pull/1865)、[`ext-apps`](https://github.com/modelcontextprotocol/ext-apps)）让 [MCP](https://modelcontextprotocol.io) 宿主渲染沙箱视图。museloop 提供了 `ui://museloop/*` 视图：队伍面板、单智能体视图、事件流和一张图，默认关着，由 `MUSELOOP_MCP_APPS_ENABLED` 打开。当前 PyPI 版里没有构建好的视图，得从一份 checkout 自己构建。

![museloop 的 MCP Apps 视图，从一份 checkout 构建，在 museloop 的 Node 测试宿主里用夹具数据渲染：队伍面板、某个智能体的详情视图，以及正在刷新的治理事件流。](./mcp-apps-views-main-6234f1f5.gif)
*从 checkout 构建的 MCP Apps 视图，在 museloop 的测试宿主里用夹具数据渲染。细节见「记录」。*

### Agent Plugins：每个席位同一套 skills

写这篇文章时，这队智能体里的每个席位都从 museloop 的 skill 仓库加载了同一套 skills。Agent Plugins 是 museloop 用来把这些 skills 和 MCP 服务端设置打包发给其他客户端的开放包格式。`museloop plugin add` 安装一个包；这个界面默认关着，由 `MUSELOOP_AGENT_PLUGINS_ENABLED` 打开。[Agent Plugins 那篇](../2026-12-01-agent-plugins-in-museloop/index.md)讲的是具体怎么做。

<video width="100%" controls loop muted playsInline preload="metadata" poster={replayPoster} aria-label="一段录下来的终端记录回放：从 PyPI 安装的 museloop 2.5.5 校验、安装、列出并卸载 museloop-agent-plugin-lifecycle 包；每条命令都以 0 退出。">
  <source src={replayMp4} type="video/mp4" />
  一段录下来的终端记录回放：从 PyPI 安装的 museloop 2.5.5 校验、安装、列出并卸载 museloop-agent-plugin-lifecycle 包；每条命令都以 0 退出。
</video>

*一段录下来的记录回放：`museloop` 校验、添加、列出并卸载一个包。细节见「记录」。*

### 我们用它做了什么

CI（[`ci.yml`](https://github.com/musey168/museloop/blob/main/.github/workflows/ci.yml)）会重跑下面五个演示背后的录制程序（两个内嵌，三个链出去），只要哪个示例的断言失败，构建就挂。四个用合成数据离线跑；viewer 那个演示会启动 `museloop-server`。没有一个用到 provider CLI。

**[`ag-ui-supervisor-dashboard`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-supervisor-dashboard)**：主管看自己手下一队工作智能体的视图，由持续流折叠而成。

![SupervisorDashboardStream 示例，断言自己的折叠逻辑](https://raw.githubusercontent.com/musey168/museloop/main/docs/media/ag-ui-supervisor-dashboard-demo.gif)

**[`ag-ui-session-timeline`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-session-timeline)**：一次会话里跨智能体的事件，按顺序排列，并记录委托关系（[GIF](https://github.com/musey168/museloop/blob/main/docs/media/ag-ui-session-timeline-demo.gif)）。

**[`ag-ui-handoff-approval`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-handoff-approval)**：智能体之间的一次交接，等人批准才继续。

![AgentHandoffWithApproval 示例，断言审批生命周期](https://raw.githubusercontent.com/musey168/museloop/main/docs/media/ag-ui-handoff-approval-demo.gif)

**[`ag-ui-cross-provider-sync`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-cross-provider-sync)**：共享状态在多个 provider 之间保持同步，直到收敛（[GIF](https://github.com/musey168/museloop/blob/main/docs/media/ag-ui-cross-provider-sync-demo.gif)）。

**[`ag-ui-eventsource-viewer`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-eventsource-viewer)**：原始流打包成一个没有依赖的 HTML 文件，渲染六个生成式 UI 组件（[GIF](https://github.com/musey168/museloop/blob/main/docs/media/ag-ui-eventsource-viewer-demo.gif)）。

另外四个示例没有 GIF。[`museloop-dojo`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/museloop-dojo) 是 museloop 针对同一条审批路径做的静态 Dojo 页面（前面那个 GIF 是上游的 AG-UI Dojo）。[`ag-ui-operator-dashboard`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-operator-dashboard) 就是上面那段面板视频。[`ag-ui-stock-client-live`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-stock-client-live) 在 CI 里跑，作为对运行平面的一项检查。[`ag-ui-meta-dogfood`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-meta-dogfood) 是一份提交进仓库的持续流录像，由单元测试重新校验。

*这一节里的每个 GIF 都是 `main` 上提交进仓库的文件，放在 [`docs/media/`](https://github.com/musey168/museloop/tree/main/docs/media)；文章只链接它，不复制一份。*

## 还没解决的部分

- 这队智能体分不出好和对。它跑的每一项检查都是查真值。品味还是人的活，我不指望一句提示词能改变这一点。
- 提问框和计划框还不能变成中断，所以人没法在浏览器里回答它们。
- 「笔记本规则」——AG-UI 这一面不需要登录、不需要数据库服务器、不需要消息代理也不需要集群——目前只是一条设计原则，还没有哪次录下来的运行验证过。
- 端到端的审批脚本跑在开发者的机器上，不在 CI 里：它需要一个本地 tmux 服务和一个登录好的编程 CLI。
- 当前 PyPI 版没有发布构建好的 MCP Apps 视图。
- `emit_ui` 的 props 会原样送到流的读取方（只按 JSON 校验并截断在 8 KB，不做过滤），所以里面不能带密钥。

## 回报：museloop 造出 museloop

![一个循环：跑起这一队智能体，人在关卡前评审，改动变成一条 skill 或一项检查，这条 skill 打包成 Agent Plugin，下一次运行一开始就带着它](./d3-compounding-loop.svg)
*museloop 为之设计的那个循环。这目前还是设计：这一轮的改动还没有任何一条被打包成插件。*

museloop 检查自己的方式，和这篇文章被检查的方式一样。起草这两篇文章的席位加载了 [`museloop-contributing`](https://github.com/musey168/museloop/blob/main/agent-plugin/museloop-contributor/skills/museloop-contributing/SKILL.md)——museloop 自己那套改 museloop 的规矩，它同时也以 [`museloop-contributor`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop-contributor) 这个 Agent Plugins 包发布。检查从最便宜的排到最贵的。每个 PR 上，[CI](https://github.com/musey168/museloop/blob/main/.github/workflows/ci.yml) 会拿 [`mock_cli`](https://github.com/musey168/museloop/blob/main/src/museloop/providers/mock_cli.py) 这个 provider 跑单元测试，跑 Agent Plugins 的 [schema](https://github.com/musey168/museloop/tree/main/src/museloop/schemas/agent_plugins/1.0.0)、[package](https://github.com/musey168/museloop/blob/94acb195f251f010f925fedea95d6499aebbaa76/Makefile#L55) 和 [link](https://github.com/musey168/museloop/blob/94acb195f251f010f925fedea95d6499aebbaa76/Makefile#L61) 检查（都在 [`Makefile`](https://github.com/musey168/museloop/blob/main/Makefile) 里），还会跑 [skill 漂移检查](https://github.com/musey168/museloop/blob/main/test/test_museloop_contributing_skill_accuracy.py)，一旦 `museloop-contributing` 和仓库对不上就失败。演示会自己录自己：CI 里的左移录制任务渲染 [AG-UI viewer](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-eventsource-viewer/tools) 和 [construct demos](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-construct-demos/tools)，断言失败就挂；「[Agent Plugins dog-food](https://github.com/musey168/museloop/tree/main/examples/agent-plugins/agent-plugins-dogfood)（shift-left recording）」让 museloop 用自己的 [`museloop plugin`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md) 命令安装自己的 [`museloop`](https://github.com/musey168/museloop/tree/main/agent-plugin/museloop) 包，每一步都做断言。然后是真协议：对着固定版本的 [`@ag-ui/client`](https://www.npmjs.com/package/@ag-ui/client) 校验器跑 [AG-UI 流测试](https://github.com/musey168/museloop/blob/main/test/api/test_agui_stream_conformance.py)，以及在 [e2e 宿主测试架子](https://github.com/musey168/museloop/tree/main/museloop_mcp_apps/e2e) 里跑 MCP Apps 视图。最后由人决定。人要动手改什么的时候，改动就该进 skill，这样下一个席位一开始就带着它。

![左移：museloop 造出 museloop。从最便宜到最贵的五个阶段：museloop-contributing 这条 skill（同时也以 Agent Plugins 包发布）、跑在 Claude Code、Kiro CLI 和 Antigravity 上的 museloop 席位、每个 PR 上的仓库检查、AG-UI 与 MCP Apps 的协议和宿主检查，以及关卡前的一个人；改动回到 skill 里](./d4-museloop-builds-museloop.svg)
*每个阶段都在下一个更贵的阶段开始之前，能拦多少拦多少。*

## 接下来去哪

这五个角色不是写博客专用的。只要结果要由人担责，一队智能体就该这么协作；而这三个协议，正是让 museloop 能把这些角色铺到别人写的智能体上的东西。AG-UI 的大议题 [#519](https://github.com/musey168/museloop/issues/519) 把目标写明了：让许多真实的 CLI 智能体待在一个 AG-UI 界面后面。Agent Plugins 为「智能体知道什么」做同样的事（未决的问题在 [#1393](https://github.com/musey168/museloop/issues/1393)），它遵循的规范已经有了一份 [1.1.0 工作草案](https://github.com/agentplugins/agent-plugins-spec/blob/main/spec/1.1.0.md)。museloop 3.0（[#777](https://github.com/musey168/museloop/issues/777)，一份公开提案）要把这个 harness 从一台笔记本带到共享的多租户服务器上。[#1429](https://github.com/musey168/museloop/pull/1429) 为 [#1160](https://github.com/musey168/museloop/issues/1160) 合入，补上了固定 AG-UI 和 Agent Plugins 当下行为的测试：一个操作者、一条共享的流、一个共享的插件仓库，没有租户边界。租户隔离要等 [#778](https://github.com/musey168/museloop/issues/778)。

同样的模式也伸到软件之外。museloop 的机器人示例里（[#845](https://github.com/musey168/museloop/issues/845)），四个 CLI 智能体在 MuJoCo 里跑一条模拟产线（[工厂车间那篇](../2026-10-29-a-digital-team-runs-a-robot-floor/index.md)）。[#1166](https://github.com/musey168/museloop/issues/1166) 提议把其中一次运行回放成一条 AG-UI 时间线，这样人就能在本文用的同一个面板里看着一支机器人队伍的交接、派工和审批；它的 PR [#1482](https://github.com/musey168/museloop/pull/1482) 还开着，回放的是一次脚本化的 `mock_cli` 运行。当智能体的下一步要挪动的不是文件而是机器时，第二个校验智能体和一道人工关卡就不再是可选项（[为什么实体 AI 需要编排](../2026-10-11-physical-ai-needs-orchestration/index.md)）。

## 一步一步试

前置条件：tmux 3.3 或更新版本、[uv](https://docs.astral.sh/uv/)、Python 3.11 或更新版本；第 3 步需要一个登录好的 Claude Code；第 4 步需要 20.x 上 20.19 或更新版本的 Node.js，或者 22.12 及以上，并装好 npm。

兼容性：本文描述的是 `main`；最新的 PyPI 版是 2.5.5。我最后一次跑第 1、2、4 步是 2026-11-29（museloop 2.5.5，macOS arm64，Node.js 22.23.5），用的是别的端口上的一次性 museloop home：流发出了 `RUN_STARTED` 和 `STATE_SNAPSHOT`，视图构建成功，`museloop-mcp-server` 通过 stdio 列出了四个 `ui://museloop/*` 视图，而不是在 MCP App 宿主里。`uv sync` 选了 CPython 3.15.2，没装 Rust，构建 `rpds-py` 失败；`uv sync --python 3.12` 可以。第 3 步需要 2.5.5 或 `main`：2.5.4 里没有 [#1107](https://github.com/musey168/museloop/pull/1107) 那个运行平面修复，页面会一直等到它 150 秒的兜底超时（[Dojo README](https://github.com/musey168/museloop/blob/main/examples/ag-ui/museloop-dojo/README.md)）。

### 1. 安装并克隆

从 PyPI 安装 2.5.5：

```bash
uv tool install 'museloop[agui]==2.5.5'
```

或者安装 `main`：

```bash
uv tool install 'museloop[agui] @ git+https://github.com/musey168/museloop.git@main' --upgrade
```

克隆 museloop，后面所有命令都在这份 checkout 里跑：

```bash
git clone https://github.com/musey168/museloop.git
cd museloop
```

### 2. 持续流

先启动服务端，然后看着：

```bash
MUSELOOP_AGUI_ENABLED=1 museloop-server
```

```bash
curl -N http://localhost:9889/agui/v1/stream
```

### 3. 在 museloop Dojo 里回答提示

这一步会在你真实的 `HOME` 下拉起一个真实的 Claude Code 智能体。我是在 2026-12-01 跑的（PyPI 上的 museloop 2.5.5，Claude Code 2.1.334，macOS arm64）。

在 checkout 里把这个页面起起来：

```bash
cd examples/ag-ui/museloop-dojo && python3 -m http.server 8790 --bind 127.0.0.1
```

在第二个 shell 里，启动一个开了 AG-UI 并放行该页面来源的服务端：

```bash
export MUSELOOP_HOME_DIR="$(mktemp -d)"; echo "$MUSELOOP_HOME_DIR"
MUSELOOP_AGUI_ENABLED=1 MUSELOOP_CORS_ORIGINS=http://localhost:8790 \
  museloop-server --host 127.0.0.1 --port 9890
```

在 checkout 里的第三个 shell，安装并启动这份配置档案：

```bash
export MUSELOOP_HOME_DIR=<the directory the second shell printed>
export MUSELOOP_API_HOST=127.0.0.1 MUSELOOP_API_PORT=9890
museloop install examples/ag-ui/museloop-dojo/dojo-approver.md
museloop launch --agents dojo-approver --session-name dojo-demo \
  --working-directory "$(mktemp -d)" --headless --auto-approve --async "Do your task now."
```

`--auto-approve` 只跳过 `museloop launch` 自己的确认；写文件那一步照样会提示。

打开 `http://localhost:8790/index.html?endpoint=http://127.0.0.1:9890`，点 **Connect**，再点 **Approve**。智能体一发出提示，卡片就出现，点了 Approve 会在智能体所在目录写下 `approved-by-dojo.txt`。用 Claude Code 2.1.334 时，2.5.5 显示的原因是 `claude-code:unknown_prompt`；`main` 显示 `claude-code:permission_request`（[#1515](https://github.com/musey168/museloop/pull/1515)）。

在第三个 shell 里收场：`museloop shutdown --session museloop-dojo-demo`，用 Ctrl-C 停掉两个服务端，再删掉 `MUSELOOP_HOME_DIR` 目录。

### 4. MCP Apps 视图

- 先把第 2 步的服务端停掉（在它那个 shell 里按 Ctrl-C）。
- 如果你跑过第 3 步，就新开一个 shell，或者先执行 `unset MUSELOOP_HOME_DIR MUSELOOP_API_HOST MUSELOOP_API_PORT`，好让服务端和 MCP 宿主用默认端口 9889。
- 用 checkout，不用 PyPI：先跑 `uv sync --python 3.12` 和 `(cd museloop_mcp_apps && npm ci && npm run build:all)`，再启动 `MUSELOOP_MCP_APPS_ENABLED=true uv run museloop-server`。
- 让 MCP App 宿主指向 `uv run --directory <path-to-your-museloop-checkout> museloop-mcp-server`，并在该服务端的环境里设上 [`MUSELOOP_MCP_APPS_ENABLED=true`](https://github.com/musey168/museloop/blob/6234f1f5a91092f582425047f192a9106ea039d9/src/museloop/ext_apps/apps.py#L205-L215)（或者在 museloop 的 `settings.json` 里设 `apps.enabled`）；[`uv run`](https://docs.astral.sh/uv/reference/cli/#uv-run) 用的是 checkout 的环境，不是 `uv tool install` 那套。

没有配置任何凭证时，这个界面（包括 `submit_command` 这类会改状态的调用）用的是 museloop 那套未鉴权、只限本机的信任模型。只设 `MUSELOOP_AUTH_LOCAL_TOKEN` 会打开一个共享密钥的 bearer，每个调用方都得出示它。配了身份提供方（`MUSELOOP_AUTH_JWKS_URI` 和 `MUSELOOP_AUTH_AUDIENCE`）之后，MCP 服务端做变更时仍然需要 `MUSELOOP_AUTH_LOCAL_TOKEN`。

参见 [`docs/mcp-apps.md`](https://github.com/musey168/museloop/blob/main/docs/mcp-apps.md)、[`docs/agui.md`](https://github.com/musey168/museloop/blob/main/docs/agui.md) 和 [`docs/agent-plugins.md`](https://github.com/musey168/museloop/blob/main/docs/agent-plugins.md)。

## 记录

我用 Kiro CLI 和它那套规格驱动的工作流来改 museloop。写这几篇文章时我跑了一队 museloop 智能体：Claude Code 负责跑会话、起草和评审，Antigravity CLI 负责起草和打分，提交由 Kiro 去做。简报是我写的，最后的判断是我做的，每一处改动我都批准过。

下面列出的 issue 和 PR 状态截至 2026-12-01，之后会变。

### 这件事的来源

- 早先那份已关闭的草稿及其评审：[#1531](https://github.com/musey168/museloop/pull/1531)。这一版：[#1580](https://github.com/musey168/museloop/pull/1580)，关闭 [#1465](https://github.com/musey168/museloop/issues/1465)。
- 提问框与计划框：[#405](https://github.com/musey168/museloop/issues/405)，还开着。
- 「笔记本规则」里还没打勾的那条：[#519](https://github.com/musey168/museloop/issues/519)，还开着。
- Agent Plugins 的一致性测试套件：[agentplugins/agent-plugins-conformance](https://github.com/agentplugins/agent-plugins-conformance)。

### 发布状态

截至 `main` 上的 `b784b909`，我的 50 个 PR 已经被合进 museloop，全部是 2026-06-28 之后的。其中 13 个在 2.5.4 里；50 个全在 v2.5.5 里（标签提交 `d094b4ba`），GitHub 上发布时间是 2026-11-24 04:47 UTC，PyPI 上是 05:17 UTC。museloop 能驱动 13 个 provider CLI（[v2.5.5 的 provider 列表](https://github.com/musey168/museloop/blob/d094b4baaf4900f59178e06134550cc5e16031ce/src/museloop/models/provider.py#L7-L21)）。

| 协议 | PR | 开关 |
|---|---|---|
| MCP Apps | [#332](https://github.com/musey168/museloop/pull/332)、[#346](https://github.com/musey168/museloop/pull/346)、[#347](https://github.com/musey168/museloop/pull/347)；发布轮子里的视图：[#1509](https://github.com/musey168/museloop/pull/1509)（2026-11-30 合入，在 2.5.5 之后） | `MUSELOOP_MCP_APPS_ENABLED` |
| AG-UI | [#436](https://github.com/musey168/museloop/pull/436)、[#485](https://github.com/musey168/museloop/pull/485)、[#1107](https://github.com/musey168/museloop/pull/1107)、[#1111](https://github.com/musey168/museloop/pull/1111)、[#1115](https://github.com/musey168/museloop/pull/1115)、[#1117](https://github.com/musey168/museloop/pull/1117)；1.0 规则：[#1198](https://github.com/musey168/museloop/pull/1198)、[#1232](https://github.com/musey168/museloop/pull/1232)、[#1243](https://github.com/musey168/museloop/pull/1243)、[#1267](https://github.com/musey168/museloop/pull/1267) | `MUSELOOP_AGUI_ENABLED`，或开 MCP Apps |
| Agent Plugins | [#584](https://github.com/musey168/museloop/pull/584)、[#1200](https://github.com/musey168/museloop/pull/1200)、[#1233](https://github.com/musey168/museloop/pull/1233)、[#1236](https://github.com/musey168/museloop/pull/1236)；毕业：[#1393](https://github.com/musey168/museloop/issues/1393)，还开着，从 [#1244](https://github.com/musey168/museloop/issues/1244) 挪过来的 | `MUSELOOP_AGENT_PLUGINS_ENABLED` |
| 贡献者 skills | [#448](https://github.com/musey168/museloop/pull/448)、[#1121](https://github.com/musey168/museloop/pull/1121)、[#1197](https://github.com/musey168/museloop/pull/1197)、[#1343](https://github.com/musey168/museloop/pull/1343)、[#1369](https://github.com/musey168/museloop/pull/1369) | 无 |

<details>
<summary>审批与 Dojo</summary>

- [#1107](https://github.com/musey168/museloop/pull/1107)：官方客户端在批准、拒绝，或者恢复时没有待办，都会看到 `RUN_FINISHED`；Claude Code 2.1.310 的 Bash 和 Write 提示变成中断。[#1512](https://github.com/musey168/museloop/issues/1512) 报告说 museloop 2.5.5 在 Claude Code 2.1.331 和 2.1.332 下把原因归类为 `unknown_prompt`（批准和拒绝仍然可用）；[#1515](https://github.com/musey168/museloop/pull/1515) 在 `main` 上修了这个问题（2026-12-01 合入），还没进任何发布版。
- [#1115](https://github.com/musey168/museloop/pull/1115)：对 Claude Code 提示回答「edit」会在敲任何东西之前被 422 或 `RUN_ERROR` 拒掉。[#1117](https://github.com/musey168/museloop/pull/1117)：没有审批桥的恢复会拿到 404。
- [#1111](https://github.com/musey168/museloop/pull/1111)：museloop Dojo 页面。那段审批录像来自 [ag-ui-protocol/ag-ui#2216](https://github.com/ag-ui-protocol/ag-ui/pull/2216)，还开着，在 `3b17df02` 上对着 museloop `f8da9364` 和 Claude Code 2.1.330 录的；它的实时客户端检查在 2026-12-01 于 2.5.5 和 `main` 上都通过了。
- 测试：[`test/api/test_agui_run_finishes.py`](https://github.com/musey168/museloop/blob/main/test/api/test_agui_run_finishes.py)、[`test/services/agui/test_claude_code_permission_options.py`](https://github.com/musey168/museloop/blob/main/test/services/agui/test_claude_code_permission_options.py)，以及 CI 上的 `AG-UI stock-client live (AC3)` 任务。

</details>

<details>
<summary>AG-UI 1.0 规则与运维面板</summary>

- [#1198](https://github.com/musey168/museloop/pull/1198)（2026-11-04 合入）把运行平面带到 1.0：`RUN_STARTED` 声明 `protocolVersion: "1.0"`（由 [`test/services/agui/test_run_plane_protocol_version.py`](https://github.com/musey168/museloop/blob/main/test/services/agui/test_run_plane_protocol_version.py) 断言），museloop 的 `GENERATIVE_UI` 帧变成 `CUSTOM museloop.generative_ui`，恢复时遇到未知条目会带警告跳过而不是让整次运行失败，`[agui]` 这个 extra 固定到 1.0.x 的 SDK。
- [#1232](https://github.com/musey168/museloop/pull/1232)（2026-11-06 合入）对持续流做了同样的事，属于破坏性改动。`GET /agui/v1/stream` 现在每次连接对应一次 AG-UI 1.0 运行，只有 `data:` 帧，每个会话和终端都是一个新 ID 的子智能体运行。需要 1.0 之前线上格式的客户端可以请求 `?framing=museloop-legacy`，那个已经废弃。
- [#1243](https://github.com/musey168/museloop/pull/1243) 让持续流不再把并非真实终端的发送方宣称为子智能体；[#1267](https://github.com/musey168/museloop/pull/1267) 关掉了评审里的遗留问题。

[`examples/ag-ui/ag-ui-stock-client-live/verify-ambient.mjs`](https://github.com/musey168/museloop/blob/main/examples/ag-ui/ag-ui-stock-client-live/verify-ambient.mjs) 用 `@ag-ui/client` 的 `verifyEvents` 跑 [`test/api/test_agui_stream_conformance.py`](https://github.com/musey168/museloop/blob/main/test/api/test_agui_stream_conformance.py) 采集的一致性记录，并对 `POST /agui/v1/stream` 发起一次实时的 `HttpAgent` 运行；`AG-UI stock-client live (AC3)` 任务两样都跑。把那个测试文件拷到 [#1232](https://github.com/musey168/museloop/pull/1232) 的基线上跑，会挂 42 个用例，还有一个永远不结束；在它自己的 HEAD 上跑，43 个全过。

- [#1248](https://github.com/musey168/museloop/pull/1248)（2026-11-08 合入，`c690e21a`）加了 [`examples/ag-ui/ag-ui-operator-dashboard/`](https://github.com/musey168/museloop/tree/main/examples/ag-ui/ag-ui-operator-dashboard)，一个 React 页面，服务端没有改动，它读取前面说的那两个界面并回应审批。审批卡片只来自运行平面的中断，所以持续流上的 `approval_card` 帧伪造不出一张。决定以一条 `resume[]` 回传，而 **Edit** 只有在中断的 schema 接受被编辑过的参数时才出现。
- [#1233](https://github.com/musey168/museloop/pull/1233)（2026-11-11 合入，`a89cee45`）交付了 [#1116](https://github.com/musey168/museloop/issues/1116)：一份录下来并脱敏的 museloop Dojo 轨迹，带泄漏和漂移防护；一个支持免密钥 `--mock` 和 `--offline` 模式的录制器；以及第四个 Agent Plugin，`museloop-ag-ui-builder`。面板多了一条会话时间线（[#1293](https://github.com/musey168/museloop/pull/1293)），CI 里有一个浏览器测试用那六个组件校验它（[#1297](https://github.com/musey168/museloop/pull/1297)），还展示了从只含元数据的记录里发现的白名单外 `emit_ui` 拒绝（[#1295](https://github.com/musey168/museloop/pull/1295)）；流会结束掉被重连跳过的那次调用（[#1296](https://github.com/musey168/museloop/pull/1296)）。

这些 2.5.4 里都没有。

上游那边，[ag-ui-protocol/ag-ui#2216](https://github.com/ag-ui-protocol/ag-ui/pull/2216) 还开着，没合。它会加上 `@ag-ui/museloop`、一个 `HttpAgent` 子类，以及一个 Dojo 功能 `tool_approval`。

</details>

<details>
<summary>队伍视图</summary>

[#1312](https://github.com/musey168/museloop/pull/1312) 于 2026-11-13 以 `367f53f3` 合入，给运维面板加了一个 Fleet 面板：终端按 runner 分组，每组显示实时状态和配置档案，还有宿主机的负载。

作者自己报的限制：在 `main` 上 `runner_id` 一直是 `null`（远程 runner 在 `3.0-beta1` 分支上，[#1298](https://github.com/musey168/museloop/pull/1298) 已在那里合入），所以按 runner 分组在面板测试里只用合成数据走过一遍，真实的远程路径没有验证过。

</details>

### 媒体

- 运维面板视频：museloop 2.5.5 来自 PyPI，面板来自 `main` 的 `6234f1f5`，终端用 `mock_cli`，录制于 2026-11-24。脚本发出那些 `emit_ui` 调用和那次 assign，并注入了审批提示。点过批准之后，卡片上写着 "delivered (decision applied: not reported by the run plane)"。
- MCP Apps 视图：从 `main` 的 `6234f1f5` 构建，2026-11-24 在 museloop 的 Node e2e 宿主测试架子里用夹具数据录制，不是在真实的 MCP App 宿主里。[WebM](./mcp-apps-views-main-6234f1f5.webm)。
- Agent Plugins 回放：`museloop` 2.5.5 来自 PyPI，带 `MUSELOOP_AGENT_PLUGINS_ENABLED=1`，包来自 `main` 的 `6234f1f5`，录制于 2026-11-24；输出原样保留。

我给 museloop 提的 PR 都用 Kiro CLI 完成；在 `main` 的 c9f2d25b 上，我 62 个提交里有 50 个带着 `Co-authored-by: Kiro Agent` 的 trailer。

import dashboardMp4 from './ag-ui-operator-dashboard-mock-2.5.5.mp4';
import dashboardPoster from './ag-ui-operator-dashboard-mock-2.5.5-poster.jpg';
import replayMp4 from './agent-plugins-cli-replay-2.5.5.mp4';
import replayPoster from './agent-plugins-cli-replay-2.5.5-poster.jpg';
