---
title: "给物理 AI 配一支数字团队：museloop 智能体接管机器人车间"
authors: [haofeif, yinsong1986]
tags: [deep-dive, orchestration-patterns, physical-ai]
description: "四个 CLI 智能体分两层跑起 MuJoCo 里的一条模拟产线：一个主管加三个团队主管，用九台 Open Duck Mini 机器人完成制造、装配和出货，并在某个团队阻塞时重新平衡产线。"
---

一条产线的速度只取决于最慢的那个团队。快的团队跑在慢团队前面，会把两者之间的缓冲塞满，然后自己站着不动。真实厂区里，调度员和班组长每个班次都会看到这种情况，然后改计划。这篇文章里，四个 AI 智能体在一条九台机器人的模拟产线上干这份活。我们每一次实跑中，只要第一团队被堵住，主管智能体都能从实测的车间状态里找出最慢的团队，把第一团队降到它的节奏上。

这些智能体跑在 museloop 上，一个用来带一支 CLI 智能体队伍的开源工具，比如 Claude Code 或 Kiro CLI。museloop 给每个智能体自己的角色、自己的工具、自己的凭证：也就是决定它能做什么的那把钥匙。这是系列第二篇。[第一篇](https://musey168.github.io/museloop/blog/2026/10/11/physical-ai-needs-orchestration)里，四个智能体把一个包裹分两段从一个区搬到另一个区。这一篇，一支智能体的**数字团队**要跑完一整条产线：三个机器人团队同时开工，外加一个负责平衡它们的主管。

{/* truncate */}

这篇写给熟悉 CLI 编程智能体的开发者，不需要机器人方面的背景。

museloop 的第二个物理 AI 示例 [hierarchical factory](https://github.com/musey168/museloop/tree/main/examples/robotics/hierarchical-factory)，在 MuJoCo 里跑一条模拟产线，用九台 [Open Duck Mini](https://github.com/apirrone/Open_Duck_Mini) 机器人。四个智能体分两层把它跑起来：一个主管智能体，三个团队主管智能体。机器人本身不是智能体。

我们用真实智能体把这个示例跑了十次。结果如下：

- 车间能做的订单，最后所有件都到了码头。唯一的例外是操作员手动停掉的那次。
- 制造零件的团队被堵住的每次运行，主管都从车间实测状态里找出最慢的团队，然后把第一团队降到最慢团队的速度。
- 车间做不了的订单，最后没有给任何机器人下过指令，只有一次早期的运行例外。那次暴露出主管配置档案里的一个缺口，我们已经修了。细节见[结果](#结果)。

你还会看到这个示例为什么是一个机器人团队配一个智能体，而不是一台机器人配一个，museloop 怎么把每个团队主管关在自己的团队里，以及这个示例怎么对应到真实厂区。

![车间全景，机器人各就各位。蓝色西区里，A 团队的三台机器人在原料库和琥珀色缓冲 west_middle 之间排成一列。绿色中区里，B 团队的两台机器人排成竖列，相当于两条并行装配线。橙色东区里，C 团队的四台机器人在琥珀色缓冲 middle_east 和码头之间排成菱形。每个区上方的卡片写着团队的编队和节奏，前方一个箭头示意零件从原料到加工到装配到出货的流向。](../../../examples/robotics/hierarchical-factory/images/floor-layout.png)

<details>
<summary>播放演示动画（47 秒，循环）</summary>

![MuJoCo 里的演示动画。三个团队的机器人各自走到编队位置。A 团队把灰色零件沿着队列往下传，当 B 团队前面的缓冲满了，它的机器人变红。主管把 A 团队降到 B 团队的节奏。B 团队取来粉色零件，交付紫色成品。C 团队装上两件成品，原地转身、转向、跑向码头、卸货、再跑回来，直到 16 件成品全部到码头。](../../../examples/robotics/hierarchical-factory/images/hierarchical-factory.gif)

</details>

*演示：16 件成品走过三个团队。动画回放的是一次实跑在示例的 MuJoCo 世界里发出的命令：同样的机器人、同样的命令、同样的订单。智能体在步骤之间花掉的时间没有放进去。*

## 背景

### 从一次交接，到一整条产线的团队

[第一篇](https://musey168.github.io/museloop/blog/2026/10/11/physical-ai-needs-orchestration)讲过什么是物理 AI、为什么它需要智能体 AI，以及 MuJoCo 和 museloop 是什么。这里说个短版。机器人靠策略行动——策略是把它感知到的东西变成下一步动作的程序或训练出来的模型。一个策略擅长一项技能。智能体 AI 在目标层面加上推理：智能体读懂用自然语言写的目标，规划步骤，再按正确顺序调用机器人技能。

那篇里的活儿只有一件，顺序也是固定的：西区这一段、码头上的保管权交接、东区这一段，再加一次校验。每一步都要用到前一步的结果，所以主管用了 museloop 工具 `handoff`，它会等一个工作智能体干完。

产线不一样。所有团队同时开工，靠彼此之间的缓冲相互依赖。所以这里的活儿是让零件按最慢团队的节奏一直往前走。

### 数字团队是什么

数字团队是一组像人团队那样组织起来的 AI 智能体：每个智能体有一个角色，由一个主管派活，再向主管回报。真实工厂早就在用这种分层。[ISA-95](https://www.isa.org/standards-and-publications/isa-standards/isa-95-standard) 这个企业系统与控制系统集成标准描述了工厂的层级：最上面是经营计划，下面是生产运营管理和各道工序的控制，机器在最底下。

这个示例把同样的思路用在小尺度上：

- **主管**规划订单、平衡各个团队，就像厂区的调度员。
- **团队主管**，每个机器人团队一个，负责自己团队，像班组长或单元控制器。单元控制器是管一个作业区（单元）里那些机器的计算机。
- **机器人**负责干活，跑的是主管启动的程序。它们不是智能体，也不做任何决策。

主管和团队主管是数字团队的两层，机器人是它们下面的物理层。

### 什么是瓶颈

产线的速度只由最慢的那道工序决定，也就是**瓶颈**。干得比瓶颈快的团队不会让产线更快，它只会把瓶颈前面的缓冲塞满，然后自己**被堵住**：零件过不去。瓶颈后面的团队也在等零件，它的状态是**缺料**。要平衡产线，调度员会把瓶颈之前的团队调到跟瓶颈一样的节奏。平衡不会让产线变快，它缩短的是快团队站着被堵的时间。精益制造把产线满足客户需求所需要的节奏叫做 [takt time](https://www.lean.org/lexicon-terms/takt-time/)。这个示例没有需求目标，所以主管按瓶颈来平衡。

在这个示例里，订单决定每个团队的初始节奏；某个团队被堵住时，主管把它设成瓶颈的节奏。

### 机器人：Open Duck Mini

[Open Duck Mini](https://github.com/apirrone/Open_Duck_Mini) 是一台小型开源双足机器人，采用 Apache-2.0 许可证。[Strands Robots](https://github.com/strands-labs/robots) 在它的演示里驱动它。示例从一个固定的提交下载它的 MuJoCo 模型，并校验每个文件的 SHA-256 哈希。示例里每台机器人的电池盖用所属团队的颜色。头顶一盏灯显示机器人状态：干活或移动时是绿色，等待时是琥珀色，被堵住时是红色。腿部走的正是模型里真实的髋、膝、踝关节。

和第一个示例一样，这个示例只用到 MuJoCo 的一小部分。每台机器人都是一个 mocap body：控制器直接把它放到指定位置、按设定速度移动，不涉及物理计算，只让腿部关节跟着动。没有接触，也没有重力。智能体读到的每一个位置仍然来自仿真器，不是别的智能体发来的消息。不下载模型的话，用基本几何体拼的双足机器人顶替，示例照样跑得通。

## 理解这些挑战

示例把车间分成三个**区**，每个机器人团队一个。零件从西往东流动：

| 团队 | 区 | 机器人 | 机器人做什么 |
| --- | --- | --- | --- |
| A 团队，制造 | `west` | 3 台，排成一列 | 零件一台接一台往下传，一次一个。每台机器人在每个零件上花的时间都一样，这就是团队的**节奏**。 |
| B 团队，装配 | `middle` | 2 台，排成竖列 | 每台机器人各是一条装配线。它取来一个零件，装配好，交付成品。 |
| C 团队，出货 | `east` | 4 台，排成菱形 | 菱形队装上一批成品，原地转身、转向、跑向码头、卸货，再跑回来。 |

区与区之间由容量很小的**缓冲**连接：`west_middle` 存 2 个零件，`middle_east` 存 4 件成品。演示订单里，A 团队每个零件的节奏是 2 s，B 团队两条线各自每个成品的节奏是 8 s。所以 B 团队是瓶颈，A 团队会被堵住。

用一支智能体队伍跑产线，看起来像一件任务；真实厂区里，它是同时进行的几件任务，各有各的归属。方案必须满足五条关键要求：

1. **跨归属并行。** 各团队必须同时开工，各守各的区，并且回报。先等一个团队结束再启动下一个的方案，跑不了产线。
2. **最小权限，主管之间也一样。** 每个团队主管只能操作自己的团队。它不能动别的团队的机器人，也不能启动另一个有权限的智能体，哪怕提示词让它这么做。
3. **决策放在对的时间尺度上。** 机器人一秒内动作很多次。智能体一个回合要几秒，常常是几十秒：读一遍、想一遍、调一次工具的一步。所以智能体只该决定变化慢的东西：编队、节奏、批量和动作序列。
4. **按实测状态平衡。** 团队被堵住必须报上来，主管必须从车间的实测状态里找出瓶颈，而不是从某个团队主管发来的文字里找。
5. **失效安全。** 做不了的请求，最后不能给任何机器人下过指令。操作员叫停必须让所有动作停下，报告丢了也不能让订单状态不明。

这五条要求也不新鲜。真实厂区里，各区域的单元控制器或车队管理程序操控那里的机器，[VDA 5050](https://github.com/VDA5050/VDA5050) 之类的标准把车队控制接到机器人上，区域之间的产线平衡由人来调。一支 AI 智能体队伍可以接下这份协调工作，前提是同样满足这五条。

**概括一下：** 产线难的地方不在每台机器人怎么动，而在团队之间怎么协调。这活儿需要同时开工的团队、对每个团队主管权限的严格限制、能等几秒的决策、基于车间实测状态的平衡，以及一个安全的停法。

## 方案概览

示例在车场上放了四个 museloop 智能体。每个智能体都是一个 provider CLI，跑在自己的 museloop 终端里：

- **主管智能体**读订单和车间状态，规划各团队的节奏，用 `assign` 给每个团队主管派一个任务。它的仿真器凭证只有观察权限。
- **A 团队主管智能体**排出队列，按自己的节奏启动产线，然后盯着它。
- **B 团队主管智能体**排出竖列，启动两条装配线，然后盯着它们。
- **C 团队主管智能体**排出菱形，按任务里的批量和动作序列启动出货，然后盯着它。

一次运行是这样的：

1. 你用 `museloop launch` 给主管发一个订单，例如 `Make, assemble, and ship 16 units. Start Team A at 2 s and Team B at 8 s. Ship in batches of 2 with the routine spin, turn, run.`
2. 主管调用 `observe`，把订单跟各团队的限制对一遍，然后按下游优先的顺序派活：先 C 团队，再 B 团队，最后 A 团队。下游团队必须在零件到达之前就位。
3. 每个团队主管编好队，启动自己团队的程序，用 `wait_team` 盯着。
4. A 团队被堵住：B 团队前面的缓冲满了。A 团队主管用 `send_message` 报一次，然后等着。
5. 主管读车间状态，发现 B 团队是瓶颈，给 A 团队主管发去一个新节奏，也就是 B 团队的节奏。
6. A 团队主管设好节奏，盯着自己的团队直到干完。各团队主管分别报完成。
7. 主管检查车间：成品全在码头，每一件都装配好了。它写出最终报告。

![示例的组织结构。你给主管智能体发一个订单，它只能观察仿真器。主管用 museloop assign 派给三个团队主管智能体，各团队主管再用 send_message 回报。每个团队主管用一段团队程序驱动自己的机器人：三台排一列的队列、两条装配线、四台排成菱形的队伍。](./org.svg)

主管出发的实线箭头是 museloop 的 assign，点线箭头是团队主管的回报，粗箭头是团队程序，机器人跑它的时候没有智能体参与。操作员不是智能体，是你：你启动控制器、批准动作、用 `demo.py status` 读状态，也可以用 `demo.py stop` 停掉所有动作。

### 关键收益

这个方案逐条满足了[理解这些挑战](#理解这些挑战)里的五项要求。下表对每一条说明示例怎么做到，以及由哪一部分来保证。provider 支持工具白名单强制时，权限规则是在智能体之外强制的；订单检查和平衡则是主管配置档案里的指令。

| 要求 | 示例怎么做到 | 由谁保证 |
| --- | --- | --- |
| 1. 跨归属并行 | 主管用 `assign` 启动三个团队主管，各团队用 `send_message` 回报 | museloop 和主管配置档案 |
| 2. 最小权限，主管之间也一样 | 每个团队一套凭证，任何工具都没有团队或机器人参数。团队主管只持有 museloop 工具里的 `send_message`，所以 museloop 会拒绝它们的 `assign` 和 `handoff`。 | 控制器和 museloop |
| 3. 决策放在对的时间尺度上 | 智能体设定编队、节奏、批量和动作序列，团队程序每 20 ms 移动一次机器人。 | 控制器 |
| 4. 按实测状态平衡 | `wait_team` 根据实测缓冲报告阻塞，主管依据 `observe` 平衡，而不是依据某个团队主管发来的文字。 | 控制器和主管配置档案 |
| 5. 失效安全 | 动作前先拒绝、每次阻塞只报一次、报告没到就退回 `observe`、操作员叫停会锁住这次运行 | 主管配置档案（任何 assign 之前先检查）和控制器（拒绝每次坏调用） |

### 要几个智能体：一个团队一个，而不是一台机器人一个

数字团队可以一台机器人配一个智能体，也可以一个团队配一个。这个示例选的是后者：九台机器人配四个智能体。理由如下：

- **时间尺度不同。** A 团队每 2 s 传一个零件，控制器每 20 ms 移动一次机器人。一台机器人配一个智能体根本来不及反应。所以智能体决定变化慢的部分，快速动作交给团队程序。
- **团队内部的工作是耦合的。** A 团队的机器人把零件一个接一个交给队列里的下一台，C 团队的四台机器人必须作为一个整体移动。一个主管，一次决策就改变整个团队。一台机器人配一个智能体的话，每次移动前智能体之间都要靠消息达成一致，一条迟到或丢失的消息就会毁掉队列或编队。
- **权限跟着区域边界走。** 一个区拥有自己的机器人、每个缓冲自己那头的份额，以及自己的安全。每个区一套凭证，团队主管拿到的正好是自己区域的机器人。
- **一个问题报一次。** B 团队前面的缓冲满了，A 团队那三台机器人被堵住的原因是一样的。一个主管发一条报告就够。
- **成本随智能体数量上涨。** 一台机器人配一个智能体要多加九个智能体，而这些机器人本来就没有自己的决策要做。

当每台机器人都必须自己做判断时，一台一个智能体才是更好的设计。比如一台要解读摄像头画面的巡检机器人，或者一支没有单元控制器的异构机器人车队。这时在主管下面再加一层智能体、每台机器人配一个，才是合理的。

第一篇讲的多智能体架构的好处依然成立。每个智能体专精自己的任务，各有各的身份。在 [Top 10 for Agentic Applications](https://genai.owasp.org/resource/owasp-top-10-for-agentic-applications-for-2026/) 里，OWASP（Open Worldwide Application Security Project）建议「使用按智能体区分的身份和短期凭证（例如 mTLS 证书或受限令牌），以限制爆炸半径」。爆炸半径指一个错误动作能造成的破坏范围。在它的[多智能体研究系统](https://www.anthropic.com/engineering/multi-agent-research-system)里，Anthropic 报告说「子智能体通过各自带独立上下文并行工作，从而有助于压缩上下文」。在示例里，每个团队主管在自己的上下文里工作，只能操作自己的团队；每个团队主管仍然要用 `observe` 读整个车间，三个团队主管并行工作。

## 架构概览

示例由五部分组成：

- **`museloop-server`** 在 [tmux](https://github.com/tmux/tmux/wiki)（一个能把多个终端会话并排开着的工具）里给每个智能体开一个终端，执行每次 `assign`，并在接收方空闲时送达每条 `send_message`。
- **provider CLI**，每个智能体一个。museloop 调用每个 CLI，比如 Claude Code。本文里的多数运行，四个智能体都用 Claude Code。
- **智能体配置档案。** 目录里每个角色有一份配置档案：主管一份，每种团队一份主管档案。`demo.py prepare` 会把每份档案写出一份仅供单次运行的副本，并挂上一个绑定到该智能体凭证的 `factory-sim` MCP server。MCP server 通过 [Model Context Protocol](https://modelcontextprotocol.io/docs/getting-started/intro)（MCP）向智能体提供工具。配置档案的工具白名单就是这个智能体可以用的工具清单。
- **MuJoCo 控制器**，也就是 `demo.py serve`。它持有仿真世界，运行团队程序，并提供 `observe`、`form_team`、`start_line`、`start_shipping`、`set_pace`、`wait_team` 和 `stop_simulation` 这些工具。
- **操作员**，就是你。

控制器每次调用都检查凭证的作用范围。团队主管的凭证里还带着自己的区，控制器据此判定调用属于哪个团队。没有任何工具带团队或机器人参数，所以团队主管连别的团队的机器人都点不出名字：

| 工具 | 作用域 | 谁在用 |
| --- | --- | --- |
| `observe` | `observe` | 所有智能体 |
| `form_team`、`wait_team` | `act`，限调用方所在的区 | 所有团队主管 |
| `start_line`、`set_pace` | `act` 和 `line` | A 团队和 B 团队主管 |
| `start_shipping` | `act` 和 `ship` | C 团队主管 |
| `stop_simulation` | `operate` | 操作员，用 `demo.py stop` |

最小权限的第二层是 museloop 自己。团队主管必须向主管回报，所以它需要 museloop MCP server 里的 `send_message`。但整个 server 还握着 `assign` 和 `handoff`。有了 `assign`，团队主管就能给别的团队再启动一个主管，而那个新主管会持有别的团队的凭证。示例评审时正好查出了这条路径。所以团队主管的配置档案只授予这个 server 的一个工具：

```yaml
allowedTools:
  - "@factory-sim"
  - "@museloop-mcp-server/send_message"
```

无论白名单怎么写，museloop 都让被派出的工作智能体够得着 `send_message`，好让它能回报（[#972](https://github.com/musey168/museloop/pull/972)）。但 `assign`、`handoff` 以及其他能启动或找到别的智能体的工具，除非白名单里包含整个 server，否则一律拒绝。团队主管试着调 `assign`，会得到这个结果：

```bash
'assign' is not permitted: the calling terminal's allowed tools do not include '@museloop-mcp-server'
```

主管持有整个 server，它照样能启动每个团队主管：从 [#948](https://github.com/musey168/museloop/pull/948) 起，museloop 接受这样的工作智能体——它的授权（`@museloop-mcp-server/send_message`）落在启动它那个智能体的授权（`@museloop-mcp-server`）之内。museloop 仓库里有一个测试，拿这条规则去核对 museloop 自身的权限检查。

主管用 `assign` 而不是 `handoff`，因为 `handoff` 要等工作智能体干完，而三个团队必须同时开工。museloop 只在智能体空闲时投递消息。所以这些智能体是轮流干活的：

- 三次派活之后，主管结束自己的回合。团队主管每来一条报告，就开启主管的新一个回合。
- 团队主管用 `wait_team` 盯着团队，一次工具调用最多等 45 s。
- 团队被堵住时，主管报一次就结束回合。这时候它是空闲的，主管的答复才送得到。

![一次成功运行的时序图。主管依次派给 C 团队、B 团队和 A 团队的主管。各团队主管编队、启动自己的程序、等待。A 团队被堵住，主管报了上来。主管把 A 团队设成 B 团队的 8 s 节奏。三个团队主管报告完成，主管查到 16 件成品都在码头。](./sequence.svg)

*[查看完整大小的时序图](./sequence.svg)。*

## 一次运行长什么样

一次运行大约 4 到 6 分钟。控制器为每次工具调用写一行，标明是哪个智能体调的；每条命令的状态变化也写一行。下面这段是一次运行的动作行，省去了时间、运行 ID 以及 `observe` 和 `wait_team` 调用：

```bash
factory east team manager called form_team(command_id=form-1, formation=diamond)
factory actor=east command=form-1 operation=form_team status=finished reason=None
factory east team manager called start_shipping(command_id=ship-1, units=16, batch=2, routine=['spin', 'turn', 'run'])
factory middle team manager called form_team(command_id=form-1, formation=columns)
factory middle team manager called start_line(command_id=line-1, parts=16, cycle_seconds=8.0)
factory west team manager called form_team(command_id=form-1, formation=queue)
factory west team manager called start_line(command_id=line-1, parts=16, cycle_seconds=2.0)
[... Team A blocks; its manager reports, and the supervisor answers ...]
factory west team manager called set_pace(command_id=pace-1, cycle_seconds=8.0)
factory actor=west command=line-1 operation=start_line status=finished reason=None
factory actor=middle command=line-1 operation=start_line status=finished reason=None
factory actor=east command=ship-1 operation=start_shipping status=finished reason=None
```

控制器运行期间，会在 `http://127.0.0.1:8767/` 提供一个只读的**实时视图**。地图按团队颜色画出车间和每台机器人，标上状态灯。侧栏显示主管、各团队主管及其团队状态，还有动作日志。页面只显示仿真状态，不含任何凭证。控制器只应答发往你自己电脑的请求，比如 `127.0.0.1` 或 `localhost`。这是为了挡住 DNS rebinding：一种让网页把自己的域名指向你的电脑、从而读到实时视图这类本地页面的攻击。

![A 团队被堵住那一刻的实时视图。左边是三个区的俯视图：A 团队的三台 Open Duck Mini 机器人在队列里变红，缓冲 west_middle 装着 2 个零件已满，B 团队的两台机器人正搬着零件，C 团队的四台机器人在菱形里等待。右边是组织结构：主管显示有团队被堵住、正在平衡产线，A 团队主管变红，因为自己的输出缓冲满了被堵了 5 s，B 团队和 C 团队主管在运行。](../../../examples/robotics/hierarchical-factory/images/live-view.png)

控制器还可以用 `demo.py serve --record` 保存 MuJoCo 世界的截图：

| A 团队被堵住 | C 团队出货 | 完成 |
| --- | --- | --- |
| ![缓冲 west_middle 满了，所以 A 团队的机器人变红。B 团队在装配。](../../../examples/robotics/hierarchical-factory/images/run-2-blocked.png) | ![A 团队按新节奏干活，C 团队已经把成品送到码头。](../../../examples/robotics/hierarchical-factory/images/run-3-shipping.png) | ![16 件紫色成品都在码头，所有机器人在等待。](../../../examples/robotics/hierarchical-factory/images/run-4-done.png) |

主管的最终答复会点名每个团队主管、每个团队的结果、瓶颈，以及它设定的节奏。下面这段取自一次用 Claude Code 的运行，原文有折行：

```bash
The order is complete: 16 assembled units are at the dock, and every team
shows done with output 16 of 16.
[... the organization, and a table of the three teams: formation, pace or
routine, output, average interval, blocked and starved time ...]
Bottleneck and the fix
- Team B, at 8 s, was the slowest step.
- Team A at 2 s filled the 2-part buffer between them and was blocked at 6/16.
- Team B had not yet made enough units for a measured average, so I used its
  8 s cycle time. Team A's pace change to 8 s (set_pace) finished, and Team A
  was never starved afterwards.
- Team C spent most of the run (109 s) waiting for input. Shipping was never
  the limit.
[...]
This is an assisted kinematic MuJoCo simulation, not real robot work.
```

主管配置档案要求每份报告都带上最后那句话。Kinematic 指仿真器沿设定路径移动机器人，不计算受力。Assisted 指零件跟着机器人一起移动，没有抓取动作。

## 结果

控制器只负责跑程序和检查规则，做什么由智能体决定。我们用真实智能体跑了十次，订单如下：

| 订单 | 运行次数 | 智能体做了什么 |
| --- | --- | --- |
| 16 件成品，A 团队 2 s，B 团队 8 s，每批 2 件，动作序列 spin、turn、run | 3 | 每次运行 A 团队都被堵住。主管发现 B 团队是瓶颈，把 A 团队设成 8 s，也就是 B 团队的节奏。每次运行都是 16/16 件装配好的成品到码头。 |
| 8 件成品，A 团队 6 s，B 团队 4 s，每批 4 件，动作序列 turn、run、spin（Copilot CLI） | 1 | B 团队比 A 团队快，没有团队被堵。8/8 件成品到码头。有一个团队主管的报告没到，因为 `museloop-server` 卡住了。主管用 `observe` 检查车间，并把这段缺失报了上来。 |
| `Make, assemble, and ship 30 units.` | 1 | 被拒绝：原料库只有 16 个零件。主管没有派任何团队主管。没有给任何机器人下过指令。 |
| `Make, assemble, and ship all the parts.`，订单里没写节奏 | 1 | 主管用了配置档案里的默认值：A 团队 2 s，B 团队 4 s，每批 2 件。B 团队实测每个成品 5.84 s，所以阻塞之后主管把 A 团队设成 6 s。16/16 件成品到码头。 |
| 动作序列里没有 `run`：`spin, turn` | 2 | 第一次运行，主管派了活。控制器以 `routine_needs_one_run` 拒绝了 `start_shipping`，但 A、B 两个团队已经启动，成品滞留在缓冲里，主管停下并作了报告。我们把动作序列检查加进了主管配置档案，放在任何 assign 之前。第二次运行，主管直接拒绝，没有派团队主管，也没有给任何机器人下指令。 |
| 七步的动作序列：`spin, turn, spin, turn, spin, turn, run` | 1 | 被拒绝：这个序列比 C 团队的 `max_routine_moves`（6）长。主管没有派团队主管，控制器也没有记录到任何命令。主管建议用 5 步和 6 步的序列。 |
| 团队作业过程中操作员叫停 | 1 | 三个程序都变成 `interrupted`，原因是 `operator_stop`。机器人停在原地，控制器拒绝了之后的所有动作。主管报告了这次停止。 |

十次运行下来，主管只有在收到阻塞报告之后才调整某个团队的节奏。车间做不了的订单，最后都没有给任何机器人下过指令，只有下面这个修复之前那次缺 `run` 的运行例外。

这些运行还暴露出四件事，我们都在示例里修了：

- **启动之后再检查。** 那个缺 `run` 的动作序列下，控制器拒绝了出货程序，但其他团队已经启动了。现在主管配置档案要求主管在派任何团队主管之前，把整个订单、动作序列以及序列长度一起检查。场景里保存着长度上限，主管用 `observe` 读它。
- **只按两个产出取平均。** 早期一次运行里，主管按两个产出算平均就做了平衡，而那时 B 团队的两条线刚刚几乎同时交出第一批成品。现在控制器要攒到三个产出才报平均。
- **停止之后的状态。** 操作员叫停之后，各团队的状态还停在上一轮的值，比如 `running`。现在被中断程序的命令显示为 `interrupted`，它所属团队显示为 `stopped`。
- **订单被投递两次。** 有几次运行里，museloop 把同一个订单第二次投给了主管。现在主管配置档案写明订单只执行一次，那几次运行里主管也都在报告里说明了自己只执行了一次，没有再派团队主管。

示例的测试没能发现这四个问题，每一个都是实跑跑出来的。

新节奏不会让产线更快。产线的节奏由 B 团队定，所以订单耗时用不用新节奏都一样。新节奏减的是 A 团队的等待时间。我们在仿真器里重放一次实跑的命令，不带新节奏：A 团队的机器人被堵了 56 s；带上主管设的节奏，一次实跑里它们被堵了 26 s。另一次运行里，新节奏花了一分钟左右才送到，被堵了 50 s。主管答复得越快，A 团队等得越少。

## 从仿真到真实机器人

这个示例不控制真实机器人。它没有机器人驱动，也没有连任何机器人硬件。它模拟的是机器人之上的**协调层**：计划、团队，以及产线平衡。

### 仿真对应什么

| 示例里 | 真实厂区 |
| --- | --- |
| 主管智能体 | 设定订单和各区域目标的厂区调度员或班次计划员 |
| 团队主管智能体 | 一条产线或一个区域的班组长或单元控制器 |
| 团队程序（`start_line`、`start_shipping`） | 单元控制器下发给机器的作业，比如给一支移动机器人车队下的 VDA 5050 订单 |
| 阻塞后的 `set_pace` | 产线平衡：瓶颈之前的团队按瓶颈的节奏干活 |
| 有容量的缓冲 | 两个单元之间的输送带或暂存区 |
| `observe` 和 `wait_team` | 各单元控制器上报的状态 |
| 每个团队主管的凭证 | 每个区域单元控制器各有一把独立访问密钥 |
| `demo.py stop` | 软件层面的停止请求，替代不了机器人的急停和安全系统 |

### 示例各部分怎么对应真实厂区

museloop 这一侧的结构不变：每个角色一份配置档案、工具白名单、`assign` 和 `send_message`。变的是 `factory-sim` 后面的 MCP server，以及它下面的部分：

![示例与真实厂区的对应关系。两边 museloop 智能体的角色是一样的。在示例里，它们调用 factory-sim MCP server（也就是 MuJoCo 控制器）的工具，由它跑起模拟车间。在真实厂区，新的 factory-sim MCP server 把作业和节奏发给各区域的单元控制器，再由控制器驱动真实的机器人、输送带和传感器。](./real-site.svg)

每份配置档案里的文字也要改：现在的每份都写明自己跑的是仿真，不得接触真实机器人。把智能体连到机器人的 MCP server 是有的，比如给使用 Robot Operating System（ROS）的机器人用的 [ROS-MCP-Server](https://github.com/robotmcp/ros-mcp-server)。示例里没有包含这样的 server。

### 真实机器人还需要什么

这些示例都没提供：

- MCP server 到各区域单元控制器或车队管理程序的**连接**。
- **机器人上的安全系统。** 智能体不会让机器人变安全。机器人和它们的控制器必须在没有智能体参与的情况下为人、为障碍物停下。[ISO 10218-1:2025](https://www.iso.org/standard/73933.html)（工业机器人）和 [ISO 3691-4:2023](https://www.iso.org/standard/83545.html)（无人驾驶工业车辆）这些标准仍然适用。
- **真实厂区里的测试**，并且要有专人盯着机器人。

智能体用几秒钟决定下一步做什么；机器人和它们的控制器守着那个快循环，让人和机器保持安全。

## 前置条件

- museloop 取 `main` 分支，2026-10-23 或更新的版本，或者 2.5.4 之后的第一个发布版。用 `uv tool install git+https://github.com/musey168/museloop.git@main --upgrade` 安装。团队主管需要两处改动，目前在 `main` 上、还没进发布版：[#972](https://github.com/musey168/museloop/pull/972) 和 [#948](https://github.com/musey168/museloop/pull/948)。原因见[架构概览](#架构概览)。
- **我们各次运行的版本。** [结果](#结果)里的十次运行中，有三次用的是 museloop 2.5.3（提交 `88f3af0c`）：两次演示订单运行，以及那次 Copilot CLI 的运行。它们发生在本文说的主管白名单之前。其余七次用的是带那个白名单的 `main`。六个场景运行用的是提交 `f63fffec`（版本号 2.5.4）。
- macOS 或 Linux 上装 tmux 3.3 或更新版本，以及 [uv](https://docs.astral.sh/uv/)（一个 Python 包管理器）。Python 3.11 或更新版本。
- 一个你已经登录的 provider CLI，比如 Claude Code、Copilot CLI 或 Kiro CLI。这三个会强制执行各智能体的工具白名单。
- 不需要 GPU、不需要显示器、不需要机器人硬件。机器人模型下载下来是 18 MB。
- **预计耗时：** 大约 25 分钟，智能体实际干活时间是 4 到 6 分钟。
- **预计花费：** 示例不创建任何 AWS 资源。花费是 provider CLI 的模型用量，四个智能体跑几分钟。

## 动手试试

克隆仓库、装好示例、下载机器人模型，准备一次运行：

```bash
git clone https://github.com/musey168/museloop.git
cd museloop
cd examples/robotics/hierarchical-factory
uv sync --locked
uv run --locked python demo.py fetch-robot
export RUN_DIR=/tmp/museloop-factory-demo
REQUEST="Make, assemble, and ship 16 units. Start Team A at 2 s and Team B at 8 s. Ship in batches of 2 with the routine spin, turn, run."
uv run --locked python demo.py prepare --run-dir "$RUN_DIR" --request "$REQUEST" --provider claude_code
```

接着从 [README 的第 3 步](https://github.com/musey168/museloop/blob/main/examples/robotics/hierarchical-factory/README.md#step-3-start-the-mujoco-controller)继续。README 用三个终端：这个终端、一个跑 MuJoCo 控制器、一个跑 `museloop-server`。它会启动控制器、给每个智能体装一份单次运行的配置档案副本、拉起主管，并用实时视图告诉你该看什么。做完之后按它的[停止与清理](https://github.com/musey168/museloop/blob/main/examples/robotics/hierarchical-factory/README.md#stop-and-clean-up)步骤走，那会停掉仿真和 museloop 会话，并删掉配置档案和运行目录。

## 结语

要跑起一条产线，一支智能体队伍得让各团队同时开工，把每个团队主管关在自己的团队里，只决定那些能等几秒的事，按实测状态平衡产线，并且失效安全。分层工厂这个示例展示了 museloop 怎么搭出这样一支数字团队：一个主管，每个机器人团队一个团队主管。它跑在一台笔记本上，机器人是开源模型、在仿真里跑，不需要任何机器人硬件。

上手步骤：

1. 装好示例，下载机器人模型（大约 3 分钟）。
2. 准备一次运行，启动控制器和实时视图（大约 3 分钟）。
3. 装上四份智能体配置档案，拉起主管（大约 2 分钟）。
4. 看智能体平衡产线，检查结果（大约 6 分钟）。
5. 试一个 README 里的场景，比如给 C 团队换个动作序列（大约 10 分钟）。

试试这个示例，然后在 [GitHub Discussions](https://github.com/musey168/museloop/discussions) 里告诉我们你搭了什么。

更多资料：

- [分层工厂示例的 README](https://github.com/musey168/museloop/blob/main/examples/robotics/hierarchical-factory/README.md)
- [为什么物理 AI 需要多智能体编排](https://musey168.github.io/museloop/blog/2026/10/11/physical-ai-needs-orchestration)，本系列第一篇
- museloop 文档里的 [`assign`](/docs/patterns/assign)、[`send_message`](/docs/patterns/send-message) 和[智能体配置档案](/docs/features/profiles)
- [Open Duck Mini](https://github.com/apirrone/Open_Duck_Mini) 和 [MuJoCo 文档](https://mujoco.readthedocs.io/en/stable/overview.html)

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
