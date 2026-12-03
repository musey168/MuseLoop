# 命令行 Agent 接 Discord：现成方案、官方说明、分工建议

调研日期：2026-12-03。仓库数据（stars、最后提交）取自当日 GitHub API。

标注约定：**【官方】** 官方文档或官方源码；**【社区】** 开源项目与社区实践；**【推断】** 我基于上面材料的判断，未经实测。

## 一、结论速览

1. **Codex 没有官方 Discord 集成**，官方只做了 Slack（连接器）与手机端远程（ChatGPT 手机应用远程控制本机 Codex）。**【官方】**
2. **Claude Code 有官方 Discord 集成**，叫 Channels（研究预览），本质是把 Discord 做成一个 MCP 服务器，把消息推进正在跑的会话里。**【官方】**
3. **社区有成熟件**（cc-connect、OpenClaw、Happy、quack），但它们整体替换「聊天 ↔ 本地 Agent 会话」这一层，和 MuseLoop 的「事件→规则→Agent→卡片回执」模型正面冲突。**【社区】**
4. **终端会话汇报到 Discord，最省事的官方出口是 Codex 的 `notify` / hooks**，再由脚本调 `museloop tell`（出卡片）或 `museloop ask`（问主人）。**【官方】+【推断】**
5. **Discord 应该是决策台和回执总线，不是遥控器**：需要人拍板的、需要人知情的长任务结果进 Discord；终端交互、长输出、审批细节留在终端。**【推断】**

## 二、官方部分

### 2.1 OpenAI Codex：官方形态与边界

| 形态 | 事实 | 来源 |
|---|---|---|
| CLI 本地跑 | `codex exec` 非交互执行，一次跑完 | <https://developers.openai.com/codex/non-interactive-mode>（文档页存在，未逐字抓取正文） |
| 会话续接 | `codex exec resume <SESSION_ID>`，按 UUID 或线程名；`--last` 取最近一次；`--all` 关掉按目录过滤 | <https://github.com/openai/codex/blob/main/codex-rs/exec/src/cli.rs> |
| 会话数据落盘 | `<CODEX_HOME>/sessions/YYYY/MM/DD/rollout-<时间戳>-<thread_id>.jsonl`；归档在 `archived_sessions`；位置只能靠 `CODEX_HOME` 改 | <https://github.com/openai/codex/blob/main/codex-rs/rollout/src/recorder.rs>、<https://github.com/openai/codex/blob/main/codex-rs/rollout/src/rollout_file_name.rs> |
| 给第三方程序的正式接口 | app-server JSON-RPC：`thread/start`、`thread/resume`、`thread/list`、`thread/read`（`includeTurns`） | <https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md>、<https://github.com/openai/codex/blob/main/sdk/python/src/openai_codex/client.py> |
| 桌面 App / 网页 | Codex App（macOS、Windows）与 Codex 网页版 | <https://openai.com/index/introducing-the-codex-app>、<https://developers.openai.com/codex/app> |
| 官方聊天平台集成 | **只有 Slack**（Codex Slack 集成，可在频道或线程里委派任务），没有 Discord/Telegram | <https://openai.com/index/codex-now-generally-available> |
| 手机远程 | ChatGPT 手机应用远程连本机 Codex 主机（Codex Remote），不是 Discord | <https://developers.openai.com/codex/remote-connections>、<https://openai.com/index/work-with-codex-from-anywhere> |

**没有官方 Discord** 这一点是检索后的否定结论：官方 Codex 文档、插件目录、帮助中心只有 Slack 一个聊天平台连接器，其余远程能力都走自家 App/手机端。

### 2.2 Codex 的通知出口：给「终端汇报」用的两个官方机制

1. **`notify`（旧机制，仍可用）**：config.toml 里 `notify = ["cmd", ...]`，每轮 Agent 结束时拉起一个子进程，末尾追加一段 JSON：
   `{"type":"agent-turn-complete","thread-id":…,"turn-id":…,"cwd":…,"client":…,"input-messages":[…],"last-assistant-message":"…"}`。
   失败不打断会话。源码：<https://github.com/openai/codex/blob/main/codex-rs/hooks/src/legacy_notify.rs>。
2. **hooks（新机制）**：官方文档给出命令脚本与 MCP 工具两种形式，事件覆盖会话与工具生命周期（SessionStart、PreToolUse/PostToolUse、Stop、PermissionRequest、UserPromptSubmit、SessionEnd 等）。文档：<https://developers.openai.com/codex/hooks>；插件里的用法可参考 <https://github.com/openai/codex/tree/main/plugins>。

**【推断】** 对我们来说，第 1 条已经够用：它提供 `thread-id` 与 `last-assistant-message`，正好能把「哪个 Codex 会话、在哪个目录、这轮说了什么」映射成 MuseLoop 的一条事件/卡片。

### 2.3 Claude Code：官方已经有 Discord

**【官方】** Claude Code Channels（研究预览）：把频道做成 MCP 服务器，把消息推进**正在跑的那个会话**，而不是新开一个云会话。

- 支持频道：Telegram、Discord、iMessage。文档：<https://code.claude.com/docs/en/channels>、参考实现：<https://code.claude.com/docs/en/channels-reference>
- 用法：Claude Code 里 `/plugin install discord@claude-plugins-official`，配置 token，然后 `claude --channels plugin:discord@claude-plugins-official`。
- 硬性前提：需要 Bun；要开 **Message Content Intent**；bot 权限要 View Channels、Send Messages、Send Messages in Threads、Create Public Threads、Read Message History、Attach Files、Add Reactions。
- 访问控制：配对码 + 发送者允许名单（`/discord:access policy allowlist`）；允许名单同时管住权限审批转发。
- 限制：**事件只在会话开着时到达**；`-p` 非交互模式下需要终端输入的工具（选择题、计划审批）被关掉；组织可用 `channelsEnabled` / `allowedChannelPlugins` 关闭。
- 官方自己给的分工对照表（Cloud sessions / Claude Tag / MCP / Remote Control / Channels）就在同一页上，写得很清楚：**Channels 填的是「把外部事件推进我已经开着的本地会话」这个空档**。

**【官方】** Claude Tag（`@Claude` 在频道里开一个云会话）目前是 **Slack 专有**：<https://claude.com/docs/claude-tag/overview>。Remote Control 是从 claude.ai 或手机 App 驾驶本机会话：<https://code.claude.com/docs/en/remote-control.md>。

### 2.4 Discord 平台侧的关键约束

**【官方】**（本地研究文档已逐条记过来源，见 `docs/research/discord-platform.md`）

- 交互必须 **3 秒内**首次响应，interaction token 有效期 15 分钟：<https://discord.com/developers/docs/interactions/receiving-and-responding>
- 全局限流 50 请求/秒，另有按路由分桶的限流，读响应头动态解析：<https://discord.com/developers/docs/topics/rate-limits>
- `MESSAGE_CONTENT` 是特权 intent，不开就读不到消息正文：<https://discord.com/developers/docs/topics/gateway#message-content-intent>
- 消息正文 2000 字符；embed 描述 4096；每行最多 5 个按钮、一个消息最多 25 个；消息只能由原作者（或有 `MANAGE_MESSAGES`）编辑：<https://discord.com/developers/docs/resources/message>
- 线程：`GET /guilds/{id}/channels` 不含线程，要另查 active/archived 线程端点；频道名会被 Discord 转成小写。

## 三、社区方案

### 3.1 总表

| 项目 | stars / 最后提交 / 许可 | 谁常驻、谁执行 | 通道 | 关键机制 | 主要坑 |
|---|---|---|---|---|---|
| [chenhg5/cc-connect](https://github.com/chenhg5/cc-connect) | 16.5k / 2026-12-02 / MIT | 本机常驻进程连 Discord Gateway，本地执行 Claude Code / Codex 等 CLI | 飞书、钉钉、Telegram、Slack、Discord、企微、Matrix、Google Chat、QQ… | `thread_isolation` 每个 Agent 会话一个 Discord thread；`progress_style=compact/card` 把过程合并成一条可编辑 embed | 要开 MESSAGE_CONTENT；它自带一套桥接协议和卡片，会和我们的卡片模型撞车 |
| [openclaw/openclaw](https://github.com/openclaw/openclaw) | 395k / 2026-12-03 / MIT（OpenClaw Foundation 501(c)(3) 托管） | 常驻 Gateway + 本地 Agent runtime，多 Agent 可切换 | Discord、Slack、Telegram、WhatsApp、iMessage、Teams 等 20+ | 路由规则固定：DM 合流到 main session，频道按 `channel:<id>` 隔离，线程在键上追加 `:thread:<id>`；回复自动回到来源频道 | 体量大、概念多；默认 DM 合流容易串上下文，要改 `dmScope` |
| [slopus/happy](https://github.com/slopus/happy) | 25k / 2026-12-03 / MIT | 本机 CLI（包着 Claude Code / Codex）+ 端到端加密中继服务器 | 自家手机 App（Telegram/Slack 走中继） | 客户端本地加密，服务器只存密文；任务完成/要审批时推手机通知 | 没有 Discord；默认依赖它的云中继（可自托管） |
| [eunomie/quack](https://github.com/eunomie/quack) | 3 / 2026-06-24 / MIT | 本机 Go 进程，解析 @提及 → 建 worktree → tmux 里跑 headless Agent | Discord | 每个会话一个 thread；👀工作中→✅已答→❌出错用反应表示；thread 内用数字反应让你拍板，超时自动继续并说明；`/attach` 把会话升级成本地 tmux | 要 MESSAGE_CONTENT；安全模型简单（自己实现的配对） |
| [DomaAI/Codo](https://github.com/DomaAI/Codo) | 6 / 2026-12-03 / Apache-2.0 | 桌面 App 内编排多 Agent | Discord、Slack、Telegram | 定时/事件驱动跑 Agent，按频道汇报 | 项目新，生态小 |
| [zebbern/claude-code-discord](https://github.com/zebbern/claude-code-discord) | 236 / 2026-08-01 / MIT | 本机 bot + Claude Code | Discord | 自己实现的聊天通道 | 半年多没更新，只覆盖 Claude Code |

### 3.2 架构上的共同点

**【社区】** 三个成熟件（cc-connect、OpenClaw、quack）架构几乎一样：

```
聊天软件（Discord Gateway）  ←→  本机常驻桥接进程  ←→  本地 CLI（Claude Code / Codex）
```

桥接进程常驻、用 Gateway 长连接出去（不需要公网 IP 或端口转发），收到消息后在本地拉起 CLI 会话，把过程和结果发回聊天。这条路成熟且踩坑都填平了。

差异在于**会话与频道怎么绑**：

- cc-connect：`thread_isolation=true` 时，每个 Agent 会话开/复用一个 Discord thread，后续消息按 thread id 路由。
- OpenClaw：会话键直接编码进路由规则，频道一个键、线程再追加一段；回复按「来源路由」自动回原处。
- quack：每会话一个 thread，thread 里既是过程也是决策面板。

**【推断】** 社区共识和我们要做的卡片模型在结构上不冲突，但**语义冲突**：社区件把「聊天消息」当输入、「聊天回复」当输出，没有中间的事件/规则/回执层；它们也不会替你做「几点发一次巡检」「这条要不要等本人点头才继续」这类编排。

## 四、交互形态的社区共识

**【社区】**

1. **一线程一任务**：任何超过两轮的活都该有自己的 thread，频道只做入口。cc-connect、OpenClaw、quack 三家独立收敛到同一结论。
2. **回复回原地**：OpenClaw 明确「回复回到消息来源频道」，线程在键上追加 id，所以同一话题的追问不会跑到别处。
3. **状态用反应表示**：quack 用 👀 → ✅/❌ 表示一次任务的进展；cc-connect 用可编辑 embed 把过程压成一条（`progress_style=card`）。共同点是**不要把每一步都刷成一条消息**。
4. **决策就地做**：quack 在 thread 里用数字反应让你选选项，超时自动继续并说明它替你选了什么；Anthropic 官方 Channels 也有「权限提示转发到频道」的能力。**我们的按钮卡片就是这一层的更完整版本。**
5. **长任务要能插话**：quack 允许工作期间回消息直接打断当前回合并转向；`/attach` 可以把会话搬到本地终端接着干。
6. **坑清单**（综合三家文档 + Discord 官方文档）：
   - MESSAGE_CONTENT 不开就读不到正文；
   - 权限最小集是 View/Send Messages、Send in Threads、Create Public Threads、Read Message History、Add Reactions；
   - 3 秒交互响应窗口、15 分钟 token、50 req/s 全局限流；
   - 2000 字正文上限要拆分；
   - 多人共用时 DM 会合流进同一个会话导致上下文串味（OpenClaw 的 `dmScope` 就是为这个设的）；
   - 消息只能由原作者改，bot 改别人的消息会被拒；
   - 线程会被归档、频道名会被 Discord 转小写、bot 看不全没有 VIEW_CHANNEL 的频道。

## 五、对我们的判断

### 5.1 「薄薄一层自建」这条路合理吗

**【推断】** 合理，理由是三条硬事实：

1. **Codex 侧官方没有 Discord 件**。Anthropic 的 Channels 只服务 Claude Code，Slack 那条路也不是 Discord。想在 Discord 里驱动 Codex，要么用社区件，要么自建。
2. **社区件替换的是整个模型，不是加一层**。cc-connect/OpenClaw 把「聊天消息→Agent→聊天回复」做成一体的，把我们的规则、卡片、answerers、`museloop tell/ask/run` 都绕过去；接进来等于把 MuseLoop 变成它们的插件。
3. **我们已有的东西正是社区件缺的**：事件→规则→多 Agent 编排、卡片协议（版本、ref、幂等）、answerers 校验、`lane` 回话回原地、审计。社区件在这几项上是空白。

**我们输的地方**（要说实话）：没有成熟移动端、没有会话恢复 UI、没有线程管理、没有权限中继、社区不认我们的卡片格式。

### 5.2 终端会话的工作怎么汇报到 Discord

四条可行路径，按「改动小 ↔ 可靠性高」排序：

| 方案 | 做法 | 可靠性 | 改造成本 | 适合谁 |
|---|---|---|---|---|
| **A. Codex notify / hooks → `museloop tell`** | 在 `~/.codex/config.toml` 加 `notify = ["…/codex-report.sh"]`，脚本把 JSON 里的 `last-assistant-message`、`thread-id`、`cwd` 交给 `museloop tell`（或 `museloop emit`），中台出卡片进 Discord | 高：进程内 spawn，失败不打断会话；只在回合结束触发 | 最低：一个脚本 + 一行配置 | **Codex（推荐主路径）** |
| **B. Claude Code 官方 Channels 插件** | 装 `discord@claude-plugins-official`，`claude --channels plugin:discord@claude-plugins-official` | 官方维护，双向、能转发权限提示 | 低，但有前提：要 Bun、要 MESSAGE_CONTENT、要允许名单、会话开着才收得到 | Claude Code（可作对照） |
| **C. 把终端会话纳入 MuseLoop 派活** | 用 `museloop run <规则>` / `museloop emit` 触发；MuseLoop 已经有 codex agent（`codex exec`，线程落盘可续接），必要时用 `codex exec resume <thread-id>` 续上同一个会话 | 高：与现有编排同一套 | 中：要设计「用户在终端手敲的那一条」如何进中台 | 长期正解 |
| **D. 旁路读 `~/.codex/sessions/**/rollout-*.jsonl`** | 监听文件变化，把最后一条回复推 Discord | 低：格式非稳定契约、写盘时机不确定、会把全量敏感内容外泄 | 中 | **不建议做主路径** |

**【推断】** 主路径取 **A + C**：A 负责「会话自己完成了一轮 → 报一句」，C 负责「从 Discord 派活 → 落到 Codex 会话 → 回答回到卡片」。B 值得试，但要注意它会抢「谁来回复」这件事，容易和 MuseLoop 的卡片重复回话。

### 5.3 Discord 该扮演什么角色

**【推断】**

- **该做**：决策台（需要人拍板的卡片、按钮、超时默认选项）、异步回执总线（完成/失败/需要关注的摘要，一行结论 + 入口链接）、状态面板（一条可编辑 embed，用反应表示进展）。
- **不该做**：遥控器。官方已经把远程驾驶做完了（Codex Remote、Claude Code Remote Control、Claude Tag），我们再做一遍只会更差；也不该把终端搬进 Discord——长输出、diff、交互式审批、终端 UI 在 Discord 里都很难用，而且审批细节外发有泄露风险。
- **一条硬线**：Discord 里只放结论和入口，原始上下文留在本机（链接指回终端/网页/本地文件）。

## 六、给我们的具体建议

1. **终端汇报走 Codex 官方 `notify`**：加一个脚本，把 `agent-turn-complete` 的 `last-assistant-message` + `thread-id` + `cwd` 交给 `museloop tell`，在 Discord 出卡片；一轮一卡，不刷屏。
2. **需要人拍板时用 `museloop ask --task`**：让 Codex 自己问主人，答案回到会话继续做，避免把审批搬到 Discord 私聊里。
3. **把「终端会话」逐步收进 MuseLoop**：新工作走 `museloop run`/`museloop emit`；已经在跑的会话用 `codex exec resume <thread-id>` 续接，别开第二条线程。
4. **Discord 只留决策与回执**：过程用一条可编辑 embed + 反应（👀/✅/❌）表示；长输出留在终端，Discord 给链接。
5. **线程模型照社区共识做**：一件事一个 thread，频道只做入口；回复按 thread id 回原地，不要把话题散到频道里。
6. **Claude Code 侧试官方 Channels 当对照**，别直接当生产依赖（研究预览、要 Bun、要允许名单、会话开着才收得到）。
7. **不碰 cc-connect / OpenClaw 这类整体替身**：它们会替换掉我们的规则与卡片模型；真要用，只借鉴它的 thread 隔离与进度卡做法。
8. **不读 rollout jsonl 做主路径**：只把它当排障手段，正式接入用 app-server 的 `thread/list`/`thread/read`/`thread/resume` 这类官方接口。

## 七、来源清单

### 官方

- Codex 非交互模式：<https://developers.openai.com/codex/non-interactive-mode>
- Codex `exec resume` 参数：<https://github.com/openai/codex/blob/main/codex-rs/exec/src/cli.rs>
- Codex 会话落盘位置与文件名：<https://github.com/openai/codex/blob/main/codex-rs/rollout/src/recorder.rs>、<https://github.com/openai/codex/blob/main/codex-rs/rollout/src/rollout_file_name.rs>、<https://github.com/openai/codex/blob/main/codex-rs/rollout/src/lib.rs>
- Codex app-server 接口：<https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md>、<https://github.com/openai/codex/blob/main/sdk/python/src/openai_codex/client.py>
- Codex `notify` 实现：<https://github.com/openai/codex/blob/main/codex-rs/hooks/src/legacy_notify.rs>
- Codex hooks 文档：<https://developers.openai.com/codex/hooks>
- Codex App：<https://openai.com/index/introducing-the-codex-app>、<https://developers.openai.com/codex/app>
- Codex 远程（手机）：<https://developers.openai.com/codex/remote-connections>、<https://openai.com/index/work-with-codex-from-anywhere>
- Codex Slack 集成：<https://openai.com/index/codex-now-generally-available>
- Codex 官方仓库文档（hooks 等）：<https://github.com/openai/codex/blob/main/docs/config.md>、<https://github.com/openai/codex/blob/main/docs/exec.md>
- Claude Code Channels：<https://code.claude.com/docs/en/channels>、<https://code.claude.com/docs/en/channels-reference>、插件源码 <https://github.com/anthropics/claude-plugins-official/tree/main/external_plugins/discord>
- Claude Tag（Slack）：<https://claude.com/docs/claude-tag/overview>
- Claude Code Remote Control：<https://code.claude.com/docs/en/remote-control.md>
- Discord 交互与限流：<https://discord.com/developers/docs/interactions/receiving-and-responding>、<https://discord.com/developers/docs/topics/rate-limits>、<https://discord.com/developers/docs/topics/gateway#message-content-intent>、<https://discord.com/developers/docs/resources/message>、<https://discord.com/developers/docs/resources/channel>
- 本仓库已有的 Discord 事实整理：`docs/research/discord-platform.md`

### 社区

- cc-connect：<https://github.com/chenhg5/cc-connect>，Discord 指引 <https://github.com/chenhg5/cc-connect/blob/main/docs/discord.md>
- OpenClaw：<https://github.com/openclaw/openclaw>，路由 <https://github.com/openclaw/openclaw/blob/main/docs/channels/channel-routing.md>，主会话 <https://github.com/openclaw/openclaw/blob/main/docs/concepts/main-session.md>
- Happy：<https://github.com/slopus/happy>（原 happy-cli / happy-server 已并入）
- quack：<https://github.com/eunomie/quack>
- Codo：<https://github.com/DomaAI/Codo>
- claude-code-discord：<https://github.com/zebbern/claude-code-discord>

### 未核实 / 需要注意

- Codex 官方文档页（`/codex/non-interactive-mode`、`/codex/app`、`/codex/remote-connections`、`/codex/hooks`）正文未逐字抓取（站点拒绝脚本访问），相关结论依据搜索结果与官方仓库源码。
- Claude Code Channels 处于研究预览，协议与参数可能变；需要 Bun，且组织策略可关。
- 所有社区项目的 stars、最后提交时间是 2026-12-03 的快照。
