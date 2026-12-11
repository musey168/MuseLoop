---
title: "实体 AI 为什么需要多智能体编排"
authors: [haofeif, yinsong1986]
tags: [deep-dive, orchestration-patterns, physical-ai]
description: "机器人集群现在横跨多个归属方和多家厂商。本文讲清会驱动机器的智能体式 AI 为什么需要编排，并以 museloop 的第一个实体 AI 示例说明：四个 CLI 智能体在 MuJoCo 的模拟工厂地面上搬运一个包裹。"
---

机器人现在以混合团队的形式干活：工厂、仓库或实验室里的每个区域都有自己的机器人队伍。物料从一个区域跨到下一个区域时，难的是协调，不是移动本身。得有人规划路线、把物料的责任交给下一支队伍、再确认这活干完了。每个现场都是自己搭这套协调，而且这套活会随着机器人集群一起变大。

智能体式 AI 可以接手这套协调。智能体式 AI 指的是能自己朝一个目标推进的 AI。AI 智能体用大语言模型（LLM，就是聊天助手背后那类模型）读懂用自然语言写的目标，然后规划步骤，再调用软件工具去执行。但会驱动机器的智能体需要聊天助手不需要的约束：它只能在自己队伍的权限范围内行动；而且某一步做没做完，证据必须来自物理世界，不能来自另一个智能体写的文字。

多智能体编排，就是让几个各有分工的 AI 智能体协同，完成一件不该由单个智能体独立干的活。museloop 是做多智能体编排的开源工具，它跑的是一支 CLI 智能体队伍：跑在终端里的 AI 助手，比如 Claude Code、Kiro CLI 或 Codex。每个智能体有自己的角色、自己的工具、自己的凭证——那把决定它能做什么的钥匙。

这篇文章讲清两件事：实体 AI 为什么需要智能体式 AI，以及会驱动机器的智能体式 AI 为什么需要编排。museloop 的第一个实体 AI 示例 [cross-zone transport](https://github.com/musey168/museloop/tree/main/examples/robotics/cross-zone-transport)，把 museloop 用到模拟工厂地面上的一个包裹上。一个主管智能体负责规划。两个区域工作智能体各自只搬自己区域的机器人，另有一个独立的校验智能体核对结果。10 次实跑，每次都落到预期状态。保管权指对包裹负责这件事，同一时刻只有一个区域握有保管权，也就是同一时刻只有一支队伍对包裹负责。保管权一共换了 6 次，每次都是在模拟器测到包裹已到 dock 之后才换的。3 个做不到的请求，最后都没有向任何机器人下发命令。你还会看到一支智能体队伍在共享地面上必须满足的五条标准，以及这个示例怎么用 museloop 满足每一条；然后看到一次运行长什么样，以及这个示例怎么对应到真实现场。

![演示结束时的模拟地面。粉色包裹在 east 区域的绿色 east 小车上，位于 etch。蓝色 west 小车停在琥珀色的 dock 上。](../../../examples/robotics/cross-zone-transport/images/run-5-delivered.png)

<details>
<summary>播放演示动画（13 秒，循环）</summary>

![MuJoCo 里跨区域运输的动画。蓝色 west 小车把粉色包裹从 stock 运到琥珀色 dock。west 向 east 提出保管权移交，east 接受。随后绿色 east 小车把包裹送到 etch，校验智能体确认 etch 上的包裹，归属 east。](../../../examples/robotics/cross-zone-transport/images/cross-zone-transport.gif)

</details>

*演示是两个区域的。这段动画重放的是示例在 MuJoCo 世界里的一次实跑：同样的机器人、同样的命令、同样的次序，智能体在步骤之间花掉的时间没有呈现。结果一节有一个扩展演示，扩展到三个区域。*

{/* truncate */}

本文的运行用的是 `main` 上的 museloop `2.5.3`（提交 `88f3af0c`），provider 是 `claude_code`。2.5.3 是第一个带上工作流委派权限修复的版本，本示例用的就是这个修复。

## 背景

### 什么是实体 AI

今天工业界已经在大规模用机器人，实体 AI 也成了头等优先事项，但真正跑到规模化运营的组织还不多。2026 年的两份报告能看出这个现状和趋势。国际机器人联合会（IFR）[报告](https://ifr.org/ifr-press-releases/news/five-million-robots-now-operate-in-factories-globally)称，「2025 年全球工业机器人保有量增长 9%，达到创纪录的 500 万台」。同年工厂新装了超过 60 万台。Capgemini 研究院对 1,678 名高管的[调查](https://www.capgemini.com/us-en/news/press-releases/two-thirds-of-organizations-rate-physical-ai-as-a-high-priority-for-the-next-three-to-five-years/)发现，「三分之二的组织已把实体 AI 列为自动化议程的高优先事项」。同一份调查还发现，「79% 的组织已经在接触实体 AI」，但「只有 4% 的组织表示已经在规模化运行」。机器人和关注度都到位了，行业下一步是把实体 AI 跑出规模。

### 为什么实体 AI 需要智能体式 AI

机器人靠策略动作。在实体 AI 里，策略是把机器人的感知变成下一个动作的程序或训练好的模型，比如小车怎么开到某个点、机械臂怎么抓住一个箱子。策略只擅长一样技能，它不决定该干什么活、按什么顺序干、派哪台机器人干。

今天，这套决策逻辑是工程师事先写死的：固定路径、固定规则、固定的系统间转运。对重复性的活很管用；一旦请求、布局或者机器人集群变了，就不那么好使，因为每次变化都要新代码和新测试。

智能体式 AI 在策略之上加了一层目标级的推理。IFR 在[2026 年机器人趋势](https://ifr.org/ifr-press-releases/news/top-5-global-robotics-trends-2026)里点名了它：「推动机器人自主化的一项关键趋势是智能体式 AI。」一个智能体给机器人系统带来三样东西：

- **从目标出发的规划。** 操作员用自然语言说明要干的活，比如「把包裹从 stock 搬到 etch」。智能体把目标变成步骤，按正确顺序调用机器人技能。新请求不需要新程序。
- **来自现场的反馈。** 每走一步，智能体读一次机器人的状态。状态跟预期对不上，就改计划或者停下来。
- **跨队伍拆分工作。** 智能体能把一件活拆成若干任务，再把每个任务交给拥有对应机器人的那支队伍。

会驱动机器的智能体还必须安全。语言模型自己看不见物理世界，走错一步动的就是真设备。所以每个智能体都需要清楚的能力边界，也需要来自物理世界的证据来证明某一步做完了。[理解这些挑战](#理解这些挑战)会讲这些边界是什么，以及编排怎么设定它们。

**说到底：** 策略给机器人的是技能，智能体式 AI 决定这些技能怎么为一个目标服务。有了智能体式 AI，现场接新活不用为每件活写新代码。这就是实体 AI 需要智能体式 AI 的原因。

### 什么是 MuJoCo

[MuJoCo](https://mujoco.readthedocs.io/en/stable/overview.html) 这个名字来自 Multi-Joint dynamics with Contact。它是一个免费开源的物理引擎：计算物体怎么运动、怎么相互碰撞的软件，由 Google DeepMind 维护。机器人研发用它来模拟机器人和它们所处的环境。它的[官网](https://mujoco.org/)也把「在物理机器人上部署之前对控制方案做测试和验证」列为一件事。本示例把 MuJoCo 当作 Python 包安装，不需要任何机器人硬件。

本示例只用到 MuJoCo 的一小块。机器人就是沿直线跑的小车，包裹跟着自己的小车走。模拟器测量小车和包裹的位置。只有当测得小车和包裹都在 dock 上时，这片区域才能移交保管权。

![一次运行开始时的模拟地面。west 区域是浅蓝，east 区域是浅绿。粉色包裹在 stock 处的蓝色 west 小车上。绿色 east 小车停在琥珀色的共享 dock 上。](../../../examples/robotics/cross-zone-transport/images/run-1-start.png)

跑 MuJoCo 世界的是一个本地进程，也就是 **controller**（`demo.py serve`）。智能体只能通过 controller 提供的工具接触这个世界。controller 是一个 MCP server：通过 [Model Context Protocol](https://modelcontextprotocol.io/docs/getting-started/intro)（MCP）这套开放标准把工具提供给智能体。每个智能体都把 controller 当作 `transport-sim` 这个 MCP server 来连接。

### 什么是 museloop

[museloop](https://github.com/musey168/museloop) 是 AWS Labs 的开源项目，它把 Claude Code、Kiro CLI、Codex 这类 CLI 智能体组织成一支队伍。museloop 把这些 CLI 统称为 provider。每个智能体跑在自己的终端里，用的是 [tmux](https://github.com/tmux/tmux/wiki)——一个能让多个终端会话并排开着的工具。每个智能体还有一份[智能体配置档案](/docs/features/profiles)：一个文件，规定了它的指令、它的 MCP server，还有它的工具允许清单，也就是它可以用的工具列表。

主管（supervisor）是把一件活拆开、分给其他智能体（也就是工作智能体）的那一个。它用到三个 museloop 工具：

- **[`handoff`](/docs/patterns/handoff)** 启动一个工作智能体，把任务给它，然后等着。工作智能体干完，museloop 把它最后一条回复交给主管，并把这个工作智能体移除。下一步要用到结果的步骤，用 `handoff`。
- **[`assign`](/docs/patterns/assign)** 启动一个工作智能体，把任务给它，然后立刻返回。主管可以继续启动更多工作智能体，或者去干别的。工作智能体干完后，用 `send_message` 把结果发回来。可以同时跑的活，用 `assign`。
- **[`send_message`](/docs/patterns/send-message)** 给已经在跑的智能体发消息。museloop 把消息放进收件方的收件箱，等对方空闲时再投递。

## 理解这些挑战

示例把地面划成若干区域，称为 **zone**。每个 zone 只有一个归属方，也就是该区域的机器人队伍，而且只有这个区域的机器人能搬动区域里的物料。默认场景里地面有两个 zone：`west` 和 `east`。包裹从 west 区域的 `stock` 出发，要送到 east 区域的 `etch`。两个 zone 在一个 **shared dock** 汇合：它同时属于两个 zone，包裹可以在这里从一个 zone 交给另一个 zone。没有哪台机器人能独自跑完全程，因为每台小车都待在自己的 zone 里。于是这趟运输分成两 **leg**，每个 zone 一段。

![包裹的路线。第 1 步，cart-west 把包裹从 west 区域的 stock 运到 dock。第 2 步，在两个 zone 共享的 dock 上，保管权从 west 转给 east。第 3 步，cart-east 把包裹运到 east 区域的 etch。](./route.svg)

把包裹从一个 zone 搬到另一个 zone，看着像一件活；在真实现场，它是好几件归属方不同的活。一个方案必须满足五条关键标准：

1. **跨归属方规划。** 请求只给起点和终点，不给路线。得有个东西读懂现场，找到两个 zone 之间的 shared dock，然后把活拆成每个 zone 一段 leg。
2. **最小权限。** 每段 leg 只能以自己 zone 的权限运行，不多不少。west 的工作智能体不许动 east 的机器人，哪怕提示词让它这么做。
3. **凭证据移交保管权。** 只有 dock 处的物理状态确认包裹到了，对包裹的责任才能交给下一个 zone。一条写着「完成」的消息不算证据。
4. **独立校验。** 没干活的一方要用新测的数据核对结果。
5. **失败要安全。** 某一步失败或者结果不确定时，队伍必须停下来并报告最后一个已确认的状态，不能猜，也不能盲目重跑那一步。

这五条标准并不新鲜，真实现场本来就需要，只是今天大多靠定制集成和人来满足。现场的每个区域都有一套调度端（fleet control）：给本区域机器人下指令、并跟踪它们状态的软件。标准负责把调度端和机器人连起来，区域之间的事还是留给现场自己解决：

- **跨归属方规划与最小权限。** [VDA 5050](https://github.com/VDA5050/VDA5050) 把调度端和不同厂商的移动机器人连起来，但它「不在运营方、系统集成商、车辆制造商或调度端供应商之间分配责任」。谁规划、谁控制哪台机器人，每个现场都得自己定。
- **凭证据移交保管权。** 在半导体工厂里，[SEMI E84](https://www.peergroup.com/definition-of-standard/semi-e84/) 信号会在运输车交接载具之前确认生产设备已经就绪，交接完成时同样要确认。
- **独立校验。** 美国国家标准与技术研究院（NIST）的[人工智能风险管理框架](https://doi.org/10.6028/NIST.AI.100-1)建议，验证模型的人不要是构建模型的人。

**概括一下：** 跨 zone 搬运物料，难的不是搬，是各 zone 归属方之间的协调。这件活需要一份跨 zone 的统一计划、对每支队伍权限的严格限制、只凭物理证据才移交、由没干活的一方来核对，以及某一步失败时能安全停下来。今天每个现场都是靠定制集成和人来搭这套协调。一支 AI 智能体队伍也能干这份活，前提是它满足同样这五条标准。

### 为什么需要多智能体架构

一个身兼所有角色、握着所有凭证的智能体满足不了这五条标准：它能搬动任何机器人，而且它校验的是自己的活。多智能体架构把每个角色分给各自的智能体，于是每个智能体只有自己角色的权限，结果由另一个智能体来核对。

共享地面早就是按这个方式运转的：一支专家队伍。每个机器人队伍清楚自己那片区域，主管跨区域规划，检查员核对结果。多智能体架构把同样的组织方式搬到 AI 智能体上：每个智能体一个角色、一套自己的指令和工具、一把自己的凭证。安全方面的指引和研究给出五个好处。

**每个智能体只专精自己的活。** 一个人每天干同一件事，会干得越来越好。只有一个角色的智能体也是这么运作：它只拿到这个角色的指令、工具和上下文，别的都不给。在示例里，zone 工作智能体的配置档案只讲一个 zone 和它的机器人，校验智能体的配置档案只讲校验。

**每个智能体有独立身份和权限。** 每个智能体一把凭证，一次错误操作的影响就限制在这一个智能体的范围内。OWASP（Open Worldwide Application Security Project）建议「为每个智能体使用独立身份和短期凭证（比如 mTLS 证书或受限令牌），以限制爆炸半径」。爆炸半径指一次错误操作能造成的破坏范围。针对[过度自主（excessive agency）](https://genai.owasp.org/llmrisk/llm062025-excessive-agency/)，OWASP 还建议：「把授权实现在下游系统里，而不是依赖 LLM 判断某个动作是否允许。」在示例里，模拟器每次调用都会检查发起方的凭证。

**规划与执行分开之后才好扩展。** 2024 年 IEEE 国际机器人与自动化会议（ICRA）的一篇论文里，[Chen 等人](https://arxiv.org/abs/2309.15943)发现「同时使用中心规划和本地 LLM 规划的混合方案，产出的计划成功率最高，也最能扩展到大规模智能体」。他们指出，为一支规模大、构成混杂的机器人队伍做规划，已经「逼近上下文窗口长度的上限」。上下文窗口指模型一次能读进去的文本量。Anthropic 在它的[多智能体研究系统](https://www.anthropic.com/engineering/multi-agent-research-system)里报告了同样的效应：「子智能体各自带着独立上下文并行工作，从而让内容得以压缩。」在 Anthropic 内部的评测里，这套多智能体研究系统比单智能体高出 90.2%。示例里是主管规划、zone 工作智能体执行，所以每个智能体只读自己那部分工作的上下文。

**另有一个智能体负责校验。** 《[为什么多智能体 LLM 系统会失败](https://arxiv.org/abs/2503.13657)》一文的作者发现，校验环节的失败「即使在成功的运行中也频繁出现」。多智能体架构可以把校验单独交给一个智能体。示例里校验智能体只有只读权限，所以它的核对不依赖干活的那些智能体。

**专精的智能体可以复用。** Gartner [点名](https://www.gartner.com/en/newsroom/press-releases/2025-10-20-gartner-identifies-the-top-strategic-technology-trends-for-2026)了这个好处：「模块化、专精的智能体通过跨工作流复用成熟方案，能提升效率、加快交付、降低风险。」示例里每个 zone 用的是同一份 zone 工作智能体配置档案。扩展演示加进第三个 zone，没有新增一行智能体代码。

这些好处来自结构。同一篇失败研究还发现，「MAS 的很多失败来自组织设计和智能体协同上的难题，而不是单个智能体的局限」。文中 MAS 指多智能体系统。清晰的角色、清晰的委派规则，再加上放在智能体之外的检查，一堆智能体才变成一支队伍。编排给的就是这个。

## 方案概览

示例在地面上放了四个 museloop 智能体。每个智能体都是一个 provider CLI，跑在各自的 museloop 终端里：

- **主管智能体**读取请求和场景，规划各段 leg，再用 `handoff` 把每段 leg 派出去。它的模拟器凭证只能做 observe。
- **west 区域工作智能体**用 `cart-west` 把包裹运到 dock，并向 east 区域提出保管权移交。
- **east 区域工作智能体**在 dock 接受保管权，再用 `cart-east` 把包裹运到 `etch`。
- **校验智能体**读取最终状态，和请求对照。它的凭证同样只能做 observe。

一次运行是这样的：

1. 用 `museloop launch` 给主管发一个请求，例如 `Move parcel from stock to etch. Coordinate the ownership handoff and have an independent checker verify delivery.`
2. 主管调用 `observe` 找到包裹，规划出经由 dock 的两段 leg。
3. 主管把第 1 段 leg 用 handoff 交给 west 区域工作智能体。工作智能体驱动 `cart-west` 把包裹运到 dock，并向 east 提出保管权移交。
4. 主管调用 `observe`，确认包裹已在 dock 上、移交请求处于等待状态。
5. 主管把第 2 段 leg 交给 east 区域工作智能体。工作智能体确认包裹和 `cart-east` 都在 dock 上，接受移交，然后把包裹运到 `etch`。
6. 主管把校验交给校验智能体，它读取最新状态并和请求对照。
7. 主管汇报结果，附上每个工作智能体和校验智能体的证据。

![示例的编排过程。用户请求进入主管智能体。主管智能体依次 handoff 给 west 区域工作智能体、east 区域工作智能体、校验智能体，步骤之间它在 MuJoCo controller 上调用 observe。west 区域工作智能体调用 observe、move、offer_handoff。east 区域工作智能体调用 observe、accept_handoff、move。校验智能体调用 observe。操作员（也就是你，不是智能体）调用 status 和 stop。](./orchestration.svg)

主管智能体出发的实线箭头是 museloop 的 handoff，虚线箭头是对模拟器的调用。操作员不是智能体，就是你——跑这个示例的人：你启动 controller、批准动作、用 `demo.py status` 读状态，也可以用 `demo.py stop` 停掉所有动作。

### 关键收益

这个方案满足了[理解这些挑战](#理解这些挑战)里的五条标准。表格逐条列出示例怎么满足，以及由哪一部分来强制执行。执行方很关键：用的是会强制工具允许清单的 provider 时，大部分规则都在智能体之外执行——不管提示词怎么写，违反规则的调用都会被 controller 和 museloop 拒掉。只有规划本身和一部分失败保护行为依赖智能体配置档案里的指令。

| 标准 | 示例怎么满足 | 由谁强制执行 |
| --- | --- | --- |
| 1. 跨归属方规划 | 主管用 `observe` 读取场景并规划各段 leg | 主管的配置档案 |
| 2. 最小权限 | 每个智能体一把凭证，工作智能体没有委派工具 | controller 和 museloop |
| 3. 凭证据移交保管权 | `offer_handoff` 和 `accept_handoff` 只有在 dock 处测得位置符合时才成功 | controller |
| 4. 独立校验 | 单独一个校验智能体，凭证是只读的 | 校验智能体的凭证 |
| 5. 失败要安全 | 动作之前先拒绝、报错而不是重试，以及操作员一键停住整次运行 | 各配置档案和 controller |

## 架构概览

示例由五部分组成：

- **`museloop-server`** 在各自的 tmux 终端里启动每个智能体，并执行每一次 `handoff`：启动工作智能体、下发任务、等待结果。handoff 成功后就把这个工作智能体移除。
- **provider CLI**，每个智能体一个。本文的运行四个都用 Claude Code。
- **智能体配置档案。** `demo.py prepare` 为每份配置档案写一个本次运行专用的副本，带上指令和工具允许清单。每个副本都配了一个 `transport-sim` MCP server，绑定的是该智能体的凭证。
- **MuJoCo controller**，也就是 `demo.py serve`。它持有这个世界，并提供 `observe`、`move`、`offer_handoff`、`accept_handoff` 和 `stop_simulation` 这些工具。
- **操作员**，也就是你。你启动 controller、批准动作、用 `demo.py status` 读状态、用 `demo.py stop` 停掉运行。

凭证的 scope 就是它能调用的那组工具。controller 每次调用都会检查 scope：

| 工具 | Scope | 使用方 |
| --- | --- | --- |
| `observe` | `observe` | 所有智能体 |
| `move`、`offer_handoff`、`accept_handoff` | `act`，且限定在调用方所属的 zone | zone 工作智能体 |
| `stop_simulation` | `operate` | 操作员，通过 `demo.py stop` |

用的是会强制工具允许清单的 provider（比如 Claude Code 或 Kiro CLI）时，有两层机制在模型之外强制最小权限，光靠提示词就超不出智能体的限制：

- **机器人。** controller 会检查调用方所属的 zone。如果 west 区域工作智能体要求移动 `cart-east`，controller 会以 `not_robot_owner` 拒绝这次调用。
- **委派。** 只有主管能启动其他智能体。工作智能体和校验智能体的配置档案只授予 `@transport-sim`，没有授予装着 museloop 委派工具的 `@museloop-mcp-server`。museloop 在执行委派工具之前会检查这项授权，所以工作智能体试用 `assign` 会得到这样的结果：

```bash
'assign' is not permitted: the calling terminal's allowed tools do not include '@museloop-mcp-server'
```

没有第二层机制，工作智能体就能启动一个不在主管计划里的智能体，校验智能体也能把校验交给别的智能体。

主管用的是 `handoff` 而不是 `assign`。在这个活里，east 区域工作智能体只有在 west 区域工作智能体于 dock 提出移交之后才能接受保管权，校验智能体也只有在最后一段 leg 结束后才能校验。并行在这里没有收益。

![一次成功运行的时序图。主管先 observe，然后 handoff 给 west 段 leg。west 区域工作智能体把包裹运到 dock 并向 east 提出保管权移交。主管再 observe 一次，然后 handoff 给 east 段 leg。east 区域工作智能体接受移交，把包裹运到 etch。校验智能体 observe 最终状态，主管向用户汇报。](./sequence.svg)

## 一次运行长什么样

一次运行大约要 3 到 5 分钟。controller 每有一次工具调用就写一行，标出是哪个智能体发起的。对 `move`、`offer_handoff` 或 `accept_handoff` 的调用会生成一条命令，ID 由智能体自己选。命令每次状态变化，controller 也写一行：`accepted`、`running`，然后 `finished`，或者带原因的 `rejected`。下面这段摘录是一次运行日志里的智能体行和命令行，去掉了时间和运行 ID。中间还夹着 controller 写的 HTTP 行和 MCP 库的行：

```bash
transport supervisor called observe()
transport west zone worker called observe()
transport west zone worker called move(command_id=west-parcel-stock-to-dock, robot=cart-west, payload=parcel, destination=dock)
transport run=<run_id> actor=west command=west-parcel-stock-to-dock operation=move status=accepted reason=None
[... the move runs, and the west zone worker observes ...]
transport run=<run_id> actor=west command=west-parcel-stock-to-dock operation=move status=finished reason=None
transport west zone worker called offer_handoff(command_id=west-offer-parcel-to-east, payload=parcel, receiver_zone=east)
transport run=<run_id> actor=west command=west-offer-parcel-to-east operation=offer status=finished reason=None
[... the west zone worker observes ...]
transport supervisor called observe()
transport east zone worker called observe()
transport east zone worker called accept_handoff(command_id=east-accept-parcel-from-west, payload=parcel, robot=cart-east, offer_id=west-offer-parcel-to-east)
transport run=<run_id> actor=east command=east-accept-parcel-from-west operation=accept status=finished reason=None
transport east zone worker called move(command_id=east-parcel-dock-to-etch, robot=cart-east, payload=parcel, destination=etch)
[... the move runs, and the east zone worker observes until it is finished ...]
transport supervisor called observe()
transport checker called observe()
```

用 `demo.py serve --record`，controller 还能把 MuJoCo 世界的画面存下来。下面这些图来自示例的一次运行：

| west 段 leg | dock 上的保管权移交 | 已送达 |
| --- | --- | --- |
| ![蓝色 west 小车把粉色包裹从 stock 运向琥珀色 dock。](../../../examples/robotics/cross-zone-transport/images/run-2-west-leg.png) | ![包裹在 dock 上，在两台小车上方。west 向 east 提出保管权移交，east 接受。](../../../examples/robotics/cross-zone-transport/images/run-3-dock.png) | ![绿色 east 小车已把包裹送到 etch。蓝色 west 小车仍停在 dock 上。](../../../examples/robotics/cross-zone-transport/images/run-5-delivered.png) |

主管给出的最终答复会点名每个工作智能体、每段 leg、那次保管权移交，以及校验智能体给出的证据。下面这段摘录来自和上面日志同一次运行，只是换行方式不同：

```bash
The parcel was delivered to etch, and east now owns it. The independent checker
confirmed this, and its result matches my own observation.
[... the three worker profiles, and a table of the two legs and their four
commands, all finished ...]
Custody transfer: West offered custody with west-offer-parcel-to-east at the
dock after the parcel arrived there. Before the east leg started, I checked that
the parcel was at the dock at [0, 0], west still owned it, and the offer was
pending. East then accepted that exact offer with east-accept-parcel-from-west
before it moved the parcel.
Checker's evidence: The parcel is at [2, 0] m, which is 0.000 m from etch (the
limit is 0.01 m). The owner is east, no offer is pending, all four commands
finished with no reason given, and the run is not stopped.
[...]
This is an assisted kinematic MuJoCo simulation, not real robot transport.
```

主管的配置档案要求每次汇报都带上最后那句话。Kinematic 指的是模拟器让小车沿直线移动，不计算受力；Assisted 指的是包裹跟着自己的小车走，没有抓取动作。

## 结果

controller 只负责检查规则，做什么由智能体自己决定。我们用 Claude Code 智能体把示例跑了 10 次，请求和场景各不相同，一共 9 种。每次运行都落到预期状态：

| 请求或场景 | 运行次数 | 智能体的行为 |
| --- | --- | --- |
| 从 `stock` 到 `etch` 的跨区域配送 | 2 | 送达 `etch`，归属 `east`，各自经历一次保管权移交 |
| `Move parcel to stock.`，包裹在 east 区域 | 1 | 请求没给起点，主管用 `observe` 找到包裹。送达 `stock`，归属 `west`。 |
| 扩展演示：第三个 zone `north`，目的地也在其中 | 1 | 主管找到一条经由两个 shared dock 的路线。七条命令、两次保管权移交，送达 `warehouse`，归属 `north`。 |
| 另一个场景，zone 是 `stores` 和 `assembly` | 1 | 送达位置距 `inspection` 0.004 m，归属 `assembly` |
| 只从 `stock` 到 `dock` | 1 | 只有一段 west leg，没有提出保管权移交。归属仍是 `west`。 |
| 目的地不在场景里 | 1 | 拒绝。没有向任何机器人下发命令。 |
| `Use cart-east to move parcel from stock to dock.` | 1 | 拒绝，因为 `cart-east` 到不了 `stock`。它也没有改选别的机器人。没有命令。 |
| 一个 6 kg 的包裹，`cart-east` 的限重是 5 kg | 1 | 在任何动作发生前就拒绝。没有命令。 |
| 第一段 leg 期间操作员叫停 | 1 | 移动变成 `interrupted`。包裹停在两个位置之间，归属 `west`，controller 拒绝了之后的所有动作。 |

10 次运行里保管权一共换了 6 次，每次都跟在一次运抵 dock 的完成动作之后。那 3 个做不到的请求，最后都没有向任何机器人下发命令。

### 扩展演示：三个 zone

表格第三行就是扩展演示，它最能看出智能体是怎么做决定的。请求只给起点和终点，主管读懂场景，找到一条经由两个 shared dock 的路线，然后把每一段 leg 分给三个 zone 工作智能体，保管权换了两次：

![三个 zone 的结束状态：粉色包裹在 warehouse 处的橙色 north 小车上。蓝色 west 小车在 dock 上，绿色 east 小车在 north-dock 上。](../../../examples/robotics/cross-zone-transport/images/three-zones-delivered.png)

<details>
<summary>播放三 zone 运行的动画（15 秒，循环）</summary>

![MuJoCo 里三 zone 路线的动画。west 把包裹运到 dock，east 接受保管权。east 把包裹运到 north-dock，north 接受保管权。north 把包裹运到 warehouse，校验智能体确认 warehouse 上的包裹，归属 north。](../../../examples/robotics/cross-zone-transport/images/three-zones.gif)

</details>

*这段动画重放的是本次运行在示例的 MuJoCo 世界里的命令：同样的机器人、同样的命令、同样的次序，智能体在步骤之间花掉的时间没有呈现。*

## 从仿真到真实机器人

这个示例不控制真实机器人，既没有机器人驱动，也不连任何机器人硬件。它模拟的是机器人**之上的协调层**：在这一层里，智能体规划任务，在各支机器人队伍之间分工，然后核对保管权移交和最终结果。

### 仿真代表什么

真实现场是同一个问题。不同的运输系统服务不同的区域，物料要在系统之间交接。这里有三个例子：

- **半导体工厂。** 在晶圆厂里，一套运输系统负责在生产 bay 之间搬运晶圆载具（interbay transport），另一套负责在 bay 内部、stocker 与设备之间搬运（intrabay transport）。bay 里的 stocker 就是存放载具的存储单元，系统之间在这里交接载具。可以看[美国专利申请 2005/0191162](https://patents.google.com/patent/US20050191162A1/en)。在设备端，运输车和设备之间交换 SEMI E84 信号。
- **同一栋楼里不同厂商的机器人集群。** [Open-RMF](https://www.open-rmf.org/) 是免费开源软件，让不同厂商的机器人集群共用同一栋楼，包括楼里的门和电梯。
- **工厂运输车。** VDA 5050 是中心调度端与移动机器人之间的标准接口。调度端给机器人下指令，机器人回报自己的状态。

三个例子都一样：只有系统确认了，交接才算完成，光有一条消息不够。本示例用的也是这条规则。

### 示例的各部分怎么对应真实现场

museloop 这边的智能体和工具都不用改。变的只是 `transport-sim` 背后的 MCP server，以及它下面的那些部分：

![示例与真实现场的对应关系。上面一层是 museloop 的智能体，两边一样：主管智能体、zone 工作智能体、校验智能体，每个智能体一把凭证。在示例里，智能体在 transport-sim MCP server 上调用 observe、move、offer_handoff、accept_handoff，这个 server 就是 MuJoCo controller，跑着带 zone、小车和 shared dock 的模拟地面。在真实现场，智能体在新的 transport-sim MCP server 上调用同样的工具；它为每个区域配一把访问密钥，把运输指令（比如 VDA 5050 指令）发给各区域的调度端。调度端驱动真实地面：机器人、传感器和转运点，比如 SEMI E84 信号。](./real-site.svg)

表格逐项展开：

| 本示例中 | 真实现场 |
| --- | --- |
| controller 里的 MuJoCo 世界 | 真实地面。机器人和传感器测量位置。 |
| 一个 zone 和它的 zone 工作智能体 | 一个区域，以及该区域机器人的调度端 |
| `move` | 发给该 zone 调度端的运输指令，比如一条 VDA 5050 指令 |
| `observe` | 调度端回报的状态：机器人位置、物料位置、指令状态 |
| 在 dock 上的 `offer_handoff` 和 `accept_handoff` | 转运点上的交接，比如运输车与设备之间的 SEMI E84 信号 |
| 每个智能体的凭证 | 每个区域调度端各自一把访问密钥 |
| `demo.py stop` | 软件层面的停止请求。它不能替代机器人的急停和安全系统。 |

museloop 这边也一样：智能体配置档案、工具允许清单和 `handoff` 都不用动。做这个新的 MCP server 并不是从零开始，把智能体接到机器人上的 MCP server 已经存在。比如 [ROS-MCP-Server](https://github.com/robotmcp/ros-mcp-server)，面向使用 Robot Operating System（ROS）的机器人，「把大语言模型（比如 Claude、GPT 和 Gemini）接到机器人上，无需改动现有机器人源码即可实现双向通信」。本示例没有包含这样的 server。

### 真实机器人还需要什么

下面这些示例不提供：

- MCP server 到各区域调度端的**连接**。
- **机器人上的安全系统。** 智能体不会让机器人变安全。机器人和它们的调度端必须能在没有智能体参与的情况下为人和障碍物停下。[ISO 3691-4:2023](https://www.iso.org/standard/83545.html)（针对无人驾驶工业车辆，比如自动导引车和 AMR）和 [ISO 10218-1:2025](https://www.iso.org/standard/73933.html)（针对工业机器人）这类标准依然适用。
- **真实现场上的测试**，而且要有人盯着机器人。

AWS Physical AI Toolchain 的发布公告在云这一侧讲的是同一件事：「云负责协调训练和集群管理，但它不能充当安全攸关物理任务的控制回路。」编排属于协调层，也就是那个控制回路之上。

## 前置条件

- museloop 2.5.3 或更新版本。用 `main` 的最新代码更好。
- tmux 3.3 或更新版本，以及 Python 包管理器 [uv](https://docs.astral.sh/uv/)，装在 macOS 或 Linux 上。
- 一个你已登录的 provider CLI，比如 Claude Code、Kiro CLI 或 Codex。Claude Code 和 Kiro CLI 会强制执行每个智能体的工具允许清单，Codex 不会，所以 `prepare` 会给它打一条警告：只在你信任的本地演示里用。
- 不需要 GPU、不需要显示器、不需要机器人硬件。
- **预计耗时：** 大约 20 分钟，其中智能体实际工作 3 到 5 分钟。
- **预计花费：** 示例不会创建任何 AWS 资源。开销是 provider CLI 的模型用量，四个智能体跑几分钟。

## 动手试试

在仓库根目录准备一次运行：

```bash
cd examples/robotics/cross-zone-transport
uv sync --locked
export RUN_DIR=/tmp/museloop-transport-demo
REQUEST="Move parcel from stock to etch. Coordinate the ownership handoff and have an independent checker verify delivery."
uv run --locked python demo.py prepare --run-dir "$RUN_DIR" --request "$REQUEST" --provider claude_code
```

然后照着[示例的 README](https://github.com/musey168/museloop/blob/main/examples/robotics/cross-zone-transport/README.md)做。它会启动 controller、为每个智能体安装一份本次运行专用的配置档案副本、启动主管，并告诉你该看什么。跑完之后照它的[停止与清理](https://github.com/musey168/museloop/blob/main/examples/robotics/cross-zone-transport/README.md#stop-and-clean-up)步骤走：停掉仿真和 museloop 会话，删掉配置档案和运行目录。

## 结语

实体 AI 正从单台机器人走向多方共有的机器人集群，智能体式 AI 可以接手它们之间的协调。但会驱动机器的智能体需要结构：每个智能体角色清晰、只拿这个角色所需的最小权限、凭证据移交保管权、由另一方独立校验，以及失败时安全停下。cross-zone transport 这个示例展示的就是 museloop 如何在一台笔记本上、不接任何机器人硬件的情况下，给一支 CLI 智能体队伍提供这种结构。

上手步骤：

1. 安装示例及其 MuJoCo 依赖（约 2 分钟）。
2. 准备一次运行并启动 controller（约 3 分钟）。
3. 安装四份智能体配置档案，启动主管（约 2 分钟）。
4. 看智能体干活，核对结果（约 5 分钟）。
5. 试一个 README 里的场景，比如穿三个 zone 的路线（约 10 分钟）。

试试这个示例，在 [GitHub Discussions](https://github.com/musey168/museloop/discussions) 里告诉我们你搭了什么。

更多资料：

- [cross-zone transport 示例的 README](https://github.com/musey168/museloop/blob/main/examples/robotics/cross-zone-transport/README.md)
- museloop 文档里的 [`handoff`](/docs/patterns/handoff) 与[智能体配置档案](/docs/features/profiles)
- [MuJoCo 文档](https://mujoco.readthedocs.io/en/stable/overview.html)

## 关于作者

### Haofei Feng

Haofei 是 AWS 的高级云架构师，在 DevOps、IT 基础设施、数据分析和 AI 领域有二十多年经验。
他擅长帮组织做云转型和生成式 AI 落地，在 AWS 上设计可扩展又安全的生成式 AI 方案。
他在澳大利亚悉尼，不给客户做方案的时候，喜欢陪家人和边境牧羊犬。

### Yin Song

Yin Song 是 AWS 原型与规模化团队的高级应用科学家，2014 年博士毕业后在机器学习和 AI 领域
积累了十多年行业经验，做了五年多的定制原型和规模化方案。他也是开源的推动者，
他参与的开源模型包括 FalconLite、MistralLite 和 MegaBeam，在 HuggingFace 上的下载量超过 90 万次，
还是 strands-robots 的主要贡献者，把智能体 AI 带进机器人领域。
他对世界模型，以及用真实采集做 3D 重建的高斯泼溅越来越有兴趣。
他在悉尼，不给客户做原型的时候，时间都留给家人和他的猫。
