# Discord Bot 交互调研（官方规则 + 社区做法 + 我们的设计）

采集日期：2026-12-03。

## 0. 取源与标注约定

**官方部分**：本机访问 `discord.com` / `docs.discord.com` 超时，因此官方文档通过 Discord 官方文档仓库 `discord/discord-api-docs`（`main` 分支）的源文件读取，引用链接指向官方文档站点 `https://docs.discord.com/developers/...`（该仓库 README 明确说明线上站点即此地址）。

**社区部分**：来自公开网页检索（Discord 官方 Support 中心、GitHub issue、开发者博客、论坛帖）。

标注约定：

- **【官方】** = 官方文档原文可直接引用的规则/字段/端点。
- **【社区】** = 他人实践或第三方经验，附出处 URL。
- **【推断】** = 我基于上述材料得出的判断，官方没有直接写这句。

---

# 一、官方硬规则与机制

## 1.1 OAuth2 安装

### scope

- **【官方】** bot 与应用命令是两个独立 scope：`bot`（把 bot 用户加进服务器）和 `applications.commands`（注册 slash command）。官方给的安装参数示例同时带这两个 scope：`{"scopes": ["applications.commands", "bot"], "permissions": "2048"}`。[来源: https://docs.discord.com/developers/resources/application]
- **【官方】** 只有 `bot` scope 时 bot 才能进服务器；只有 `applications.commands` 时可以进服务器但没有 bot 用户（示例里 user install 的 permissions 是 `"0"`）。[来源: https://docs.discord.com/developers/resources/application]
- **【官方】** bot 只能通过 OAuth2 被加进服务器，不能用普通邀请链接。[来源: https://docs.discord.com/developers/topics/oauth2#bot-vs-user-accounts]
- **【官方】** 服务器范围的安装必须由拥有 `MANAGE_GUILD` 权限的成员授权。[来源: https://docs.discord.com/developers/resources/application#installation-context]

### permissions 与 install_params

- **【官方】** `install_params` 对象只有两个字段：`scopes`（数组）和 `permissions`（**字符串**形式的权限位）。[来源: https://docs.discord.com/developers/resources/application#install-params-object]
- **【官方】** 权限位表里 `ADMINISTRATOR`（`0x8`，1 << 3）的定义是 "Allows all permissions and bypasses channel permission overwrites"。[来源: https://docs.discord.com/developers/topics/permissions#permissions-bitwise-permission-flags]
- **【官方】** v8 起所有权限都序列化为字符串（`permissions`、`allow`、`deny`），要用 Big Integer 解析。[来源: https://docs.discord.com/developers/topics/permissions]
- **【官方】** 建频道要 `MANAGE_CHANNELS`，改频道权限覆盖要 `MANAGE_ROLES`，且覆盖里只能允许/拒绝你自己拥有的权限（除非你在该频道有 `MANAGE_ROLES` 覆盖）。[来源: https://docs.discord.com/developers/resources/guild#create-guild-channel] [来源: https://docs.discord.com/developers/resources/channel#edit-channel-permissions]
- **【官方】** `Get Guild Member Permissions`（`GET /guilds/{guild_id}/permissions/member/{user_id}`）可以拿到计算后的权限位（字符串），用来在运行时判断"我能不能在这个频道发消息"。[来源: https://docs.discord.com/developers/resources/guild#get-guild-member-permissions]

**【推断】** 对我们自己的服务器：Administrator 确实省事（一次授权解决所有频道），但它同时绕过频道级覆盖，等于放弃了"每个项目频道单独收紧权限"的能力；一旦 bot token 泄露，权限就是全服务器级别。官方权限表和覆盖机制都提供了细粒度替代，所以安装参数建议只勾实际需要的位（`VIEW_CHANNEL` + `SEND_MESSAGES` + `READ_MESSAGE_HISTORY` + `EMBED_LINKS` + `USE_APPLICATION_COMMANDS` + `CREATE_PUBLIC_THREADS` + `SEND_MESSAGES_IN_THREADS` + `ATTACH_FILES`）。

## 1.2 Privileged Gateway Intents

### 三个特权 intent 各自管什么

**【官方】** 官方有一篇专门的指南 "You Might Not Need a Privileged Intent"，并写明"很多开发者是出于习惯或照抄教程才开特权 intent，最后才发现 API 提供了替代方案"。[来源: https://docs.discord.com/developers/gateway/you-might-not-need-a-privileged-intent]

| Intent | 控制什么 | 官方给的"不需要它也能做的事" |
|---|---|---|
| `GUILD_MEMBERS` (1 << 1) | `GUILD_MEMBER_ADD/UPDATE/REMOVE` 事件；拉全量成员列表 | `Get Guild Member`（按 id 查单个人）、`Search Guild Members`（按昵称/用户名搜）、`Get User`、**interaction 载荷里自带 member 对象**（无需 intent） |
| `GUILD_PRESENCES` (1 << 8) | `PRESENCE_UPDATE`（在线状态/活动/Rich Presence） | `Get User`、`approximate_presence_count`（Guild 对象里的近似在线数）、更新自己 bot 的状态 |
| `MESSAGE_CONTENT` (1 << 15) | 消息对象里的 `content`、`embeds`、`attachments`、`components`、`poll` 字段 | slash command、message context menu command（右键消息）、按钮/下拉、modal 表单 |

[来源: https://docs.discord.com/developers/gateway/you-might-not-need-a-privileged-intent]

### 什么时候需要（官方原文要点）

- **【官方】** `MESSAGE_CONTENT` 不是绑定某个事件，而是控制消息内容字段。没开它时这些字段是空字符串/空数组，**例外**是：① app 自己发的消息；② 发给 app 的 DM；③ **@ 了 app 的消息**；④ **对 app 消息的回复**（用户用 Discord 的 reply 功能、且用户开了 "ping on reply"；对 slash command 响应的回复不算）。[来源: https://docs.discord.com/developers/gateway/you-might-not-need-a-privileged-intent#message-content-intent]
- **【官方】** `GUILD_MESSAGES`（1 << 9，不是特权 intent）决定是否收到 `MESSAGE_CREATE/UPDATE/DELETE`、`MESSAGE_DELETE_BULK`；`DIRECT_MESSAGES`（1 << 12）决定 DM 里的 `MESSAGE_CREATE` 等。[来源: https://docs.discord.com/developers/events/gateway#list-of-intents]
- **【官方】** 没在后台开通就传特权 intent → 连接被 `4014` 关闭；intent 位算错 → `4013`；这两个关闭码官方都标了"不要重连"。[来源: https://docs.discord.com/developers/events/gateway#gateway-intents] [来源: https://docs.discord.com/developers/topics/opcodes-and-status-codes#gateway-gateway-close-event-codes]
- **【官方】** 用户数超过 10,000 的 app 需要提交特权 intent 审核；已验证（verification）的 app 也必须先获批。[来源: https://docs.discord.com/developers/events/gateway#privileged-intent-access-review]

**【推断】** 对我们：`GUILD_PRESENCES` 完全不需要（单人自用不看谁在线）；`GUILD_MEMBERS` 不需要（只要不按名字找成员）；`MESSAGE_CONTENT` 是唯一可能要开的——但如果入口全部是 slash command + 右键消息（context menu），官方给的例外路径可以让我们**不开** `MESSAGE_CONTENT`。

## 1.3 Slash command vs 消息里的普通回复

### 官方对两种入口的态度

- **【官方】** 官方把 slash command 明确称为文本前缀命令的替代品："The most direct replacement for text commands"，并说它支持 `string / integer / number / boolean / user / channel / role / mentionable / attachment` 全部参数类型，Discord 帮你做参数解析、校验和自动补全。[来源: https://docs.discord.com/developers/gateway/you-might-not-need-a-privileged-intent]
- **【官方】** 官方指南的决策清单第 1 条就是 "Is my bot using prefix commands that could be migrated to slash commands?"；第 3 条 "Does your bot need to read the content of messages, or does it just need to know that a message was sent?"——后者说明只靠事件触发、不读正文是官方认可的用法。[来源: https://docs.discord.com/developers/gateway/you-might-not-need-a-privileged-intent]

### global vs guild 作用域

- **【官方】** 命令名必须在同一 app、同一类型、同一作用域（global / guild）内唯一。[来源: https://docs.discord.com/developers/interactions/application-commands]
- **【官方】** 数量上限：全局 100 个 `CHAT_INPUT`、15 个 `USER`、15 个 `MESSAGE`、1 个 `PRIMARY_ENTRY_POINT`；guild 作用域同量。[来源: https://docs.discord.com/developers/interactions/application-commands]
- **【官方】** guild 命令"立即可用"（"New guild commands will be available in the guild immediately"）；global 命令的传播时间官方文档未给出数值。[来源: https://docs.discord.com/developers/interactions/application-commands#create-guild-application-command]
- **【官方】** 批量注册用 `PUT /applications/{application_id}/commands`（覆盖全部全局命令，含 slash / user / message 三类）；guild 版是 `PUT /applications/{application_id}/guilds/{guild_id}/commands`。[来源: https://docs.discord.com/developers/interactions/application-commands#bulk-overwrite-global-application-commands]

### 参数顺序限制

- **【官方】** "Required `options` must be listed before optional options"（必填参数必须排在可选参数前面）。[来源: https://docs.discord.com/developers/interactions/application-commands#application-command-object-application-command-option-structure]
- **【官方】** 命令名 1–32 字符；描述 1–100 字符；单个 choice 名称 1–100 字符。[来源: https://docs.discord.com/developers/interactions/application-commands]

### token 时效与 interaction type

- **【官方】** interaction token 有效期 **15 分钟**；必须在收到事件后 **3 秒内**发出首次响应，超时 token 失效。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback] [来源: https://docs.discord.com/developers/interactions/receiving-and-responding#followup-messages]
- **【官方】** interaction type：`PING=1`、`APPLICATION_COMMAND=2`、`MESSAGE_COMPONENT=3`、`APPLICATION_COMMAND_AUTOCOMPLETE=4`、`MODAL_SUBMIT=5`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-type]
- **【官方】** 响应 type：`PONG=1`、`CHANNEL_MESSAGE_WITH_SOURCE=4`（立即回消息）、`DEFERRED_CHANNEL_MESSAGE_WITH_SOURCE=5`（ACK 后再改，用户看到加载态）、`DEFERRED_UPDATE_MESSAGE=6`（组件专用，ACK 后改原消息，用户看不到加载态）、`UPDATE_MESSAGE=7`（组件专用，直接改原消息）、`APPLICATION_COMMAND_AUTOCOMPLETE_RESULT=8`、`MODAL=9`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-interaction-callback-type]
- **【官方】** 通过 Gateway 收到的 interaction **必须**用 HTTP 响应，不能在 Gateway 上回。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback]

## 1.4 MESSAGE_CREATE、MESSAGE_CONTENT、allowed_mentions 与通知层级

### MESSAGE_CREATE 与 MESSAGE_CONTENT 的关系

- **【官方】** `MESSAGE_CREATE` 属于 `GUILD_MESSAGES`（或 DM 的 `DIRECT_MESSAGES`）intent；`MESSAGE_CONTENT` 决定这条消息里的 `content`/`embeds`/`attachments`/`components`/`poll` 字段是否有值。[来源: https://docs.discord.com/developers/events/gateway#list-of-intents] [来源: https://docs.discord.com/developers/resources/message#message-object]
- **【官方】** 也就是说：**没有** `MESSAGE_CONTENT` 时你仍然能收到"有人发了消息"这个事件，但正文是空的；而且此时你也**看不到别人消息里的按钮**（`components` 字段同样受 MESSAGE_CONTENT 限制）。[来源: https://docs.discord.com/developers/gateway/you-might-not-need-a-privileged-intent]

### allowed_mentions

- **【官方】** `allowed_mentions` 决定消息正文/组件内容里的 mention 是否会通知到人；它总会和权限、mention 是否真的出现在正文里一起校验，避免"幽灵 ping"。[来源: https://docs.discord.com/developers/resources/message#allowed-mentions-object]
- **【官方】** **默认值随上下文不同**：普通消息默认 `parse: ["users","roles","everyone"]`（全解析，等于全频道可被 ping）；**interaction 和 webhook 只默认 `parse: ["users"]`**。[来源: https://docs.discord.com/developers/resources/message#allowed-mentions-object-default-settings-for-allowed-mentions]
- **【官方】** 官方明确写了 allowed_mentions **不保证**一定产生推送通知，影响因素包括：角色的 `mentionable` 字段、bot 是否有 `MENTION_EVERYONE`、`SUPPRESS_NOTIFICATIONS` 标志、以及**用户自己在 App 里的通知设置**。[来源: https://docs.discord.com/developers/resources/message#allowed-mentions-object]

### 通知层级（官方）

- **【官方】** 消息 flag `SUPPRESS_NOTIFICATIONS`（`1 << 12`）含义："this message will not trigger push and desktop notifications"；官方补充：设置该 flag 会**禁用推送通知，只留一个通知角标**。[来源: https://docs.discord.com/developers/resources/message#message-object-message-flags] [来源: https://docs.discord.com/developers/resources/message#allowed-mentions-object]
- **【官方】** flag `EPHEMERAL`（`1 << 6`）= 只有触发者可见；`IS_COMPONENTS_V2`（`1 << 15`）= 组件 v2；`SUPPRESS_EMBEDS`（`1 << 4`）= 屏蔽 embeds。[来源: https://docs.discord.com/developers/resources/message#message-object-message-flags]
- **【官方】** interaction 响应可设的 flag 只有 `SUPPRESS_EMBEDS`、`EPHEMERAL`、`IS_COMPONENTS_V2`、`IS_VOICE_MESSAGE`、`SUPPRESS_NOTIFICATIONS`；用 type 5（deferred）时**只允许** `EPHEMERAL`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-interaction-callback-data-structure]

### 频道级通知层级（官方 Support 中心）

- **【官方】** Discord 给每个频道/服务器提供三档通知设置：**All Messages（所有消息）/ Only @mentions（只提醒 @我的）/ Nothing（不提醒）**；用户可以右键频道名 → Notification Settings 单独覆盖某个频道，也可以对某人生效"Mute"。手机端推送还额外受"只在手机静音时段外提醒"影响。[来源: https://support.discord.com/hc/en-us/articles/215253258]
- **【社区】** 多人协作的频道里，常见做法是频道默认设成 Only @mentions，需要全员知晓的消息用 @everyone（需要 `MENTION_EVERYONE` 权限），其余消息靠角标查看——这就是 Discord 官方的三档模型本身，而不是 bot 自己造的通知系统。[来源: https://support.discord.com/hc/en-us/articles/215253258]

**【推断】** 手机推送的实际触发链是三层叠加：① 消息里有没有真的 @ 到你（受 allowed_mentions 与内容双重约束）；② 消息本身是否带 `SUPPRESS_NOTIFICATIONS`；③ 你对该频道的通知设置档位 + 手机静音时段。三层里任何一层挡住都不会推送，所以"我 @ 了 bot 怎么没收到推送"通常是第 ③ 层。**这三点官方分别写在不同页面，没有一页讲完整链路，属于我的拼接推断。**

## 1.5 附件与图片

- **【官方】** 附件对象字段：`id`、`filename`、`title`、`description`、`content_type`、`size`、`url`、`proxy_url`、`height`、`width`、`ephemeral` 等。[来源: https://docs.discord.com/developers/resources/message#attachment-object]
- **【官方】** 上传用 `multipart/form-data`；非文件参数可以放 `payload_json`（JSON 字符串）；单次发消息的请求体最大 **25 MiB**。[来源: https://docs.discord.com/developers/resources/message#create-message-limitations] [来源: https://docs.discord.com/developers/reference#uploading-files]
- **【官方】** 单文件上限默认 **20 MiB**，Nitro 用户或服务器 Boost Tier 更高；interaction 载荷里的 `attachment_size_limit` 就是按这两个值取最大算出来的。[来源: https://docs.discord.com/developers/reference#uploading-files]
- **【官方】** 附件 CDN URL 是**带签名、带过期时间**的（`ex` / `is` / `hm` 三个参数）；标准 CDN 端点（头像、图标等）不签名、不会过期；把 CDN URL 填进 embed `url` 或 webhook `avatar_url` 时可以不带参数，Discord 会自动刷新。[来源: https://docs.discord.com/developers/reference#signed-attachment-cdn-urls]
- **【官方】** 官方文档没有写"下载附件 URL 需要带 `Authorization` 头"。[来源: https://docs.discord.com/developers/reference#signed-attachment-cdn-urls]
- **【社区】** 实际工程里 CDN 附件直链越来越容易被拒：多个项目在无鉴权抓取 `cdn.discordapp.com/attachments/...` 时收到 403，绕过办法是用 bot 会话（token）去取，或干脆用本地文件路径。[来源: https://github.com/NousResearch/hermes-agent/issues/8242]
- **【社区】** 有开发者整理的服务端限制表：单文件 20 MiB、单请求 25 MiB，并提醒大图会撞限流。[来源: https://breakreach.me/discord.html]

**【推断】** 我们的图片链路应该按"**必须带 bot token 拉取**"来设计（把附件转成 base64/临时文件再交给 Agent），不要依赖匿名 CDN 直链；同时把大小上限按 20 MiB 保守设。

## 1.6 速率限制与消息长度

- **【官方】** 不要硬编码限流，应解析响应头：`X-RateLimit-Limit` / `X-RateLimit-Remaining` / `X-RateLimit-Reset` / `X-RateLimit-Reset-After` / `X-RateLimit-Bucket`；429 时还有 `X-RateLimit-Global` 与 `X-RateLimit-Scope`（`user` / `global` / `shared`）。[来源: https://docs.discord.com/developers/topics/rate-limits#header-format-rate-limit-header-examples]
- **【官方】** 429 响应体含 `retry_after`（秒）、`global`、`message`，应依据 `Retry-After` 头或 `retry_after` 字段重试。[来源: https://docs.discord.com/developers/topics/rate-limits#exceeding-a-rate-limit]
- **【官方】** 全局限流 50 请求/秒/机器人；**interaction 端点不计入 bot 的全局限流**。[来源: https://docs.discord.com/developers/topics/rate-limits#global-rate-limit]
- **【官方】** 401/403/429 计入 "invalid request" 限额：10,000 次 / 10 分钟；`X-RateLimit-Scope: shared` 的 429 不计入。[来源: https://docs.discord.com/developers/topics/rate-limits#invalid-request-limit-aka-cloudflare-bans]
- **【官方】** 消息正文上限 2000 字符；embed 标题 256、描述 4096、field.name 256、field.value 1024、footer.text 2048、author.name 256，字段最多 25 个，所有 embed 的这些字段合计不超过 6000 字符，超出返回 Bad Request。[来源: https://docs.discord.com/developers/resources/message#create-message] [来源: https://docs.discord.com/developers/resources/message#embed-object-embed-limits]
- **【官方】** 慢速模式 `rate_limit_per_user` 0–21600 秒；bot 与有 `BYPASS_SLOWMODE` 权限的用户不受影响。[来源: https://docs.discord.com/developers/resources/channel#channel-object]

## 1.7 消息编辑（PATCH）语义

- **【官方】** `PATCH /channels/{channel_id}/messages/{message_id}`：`content`、`embeds`、`flags`、`components` 由**原消息作者**可改；别人只能改 `flags`，且需要该频道的 `MANAGE_MESSAGES` 权限。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- **【官方】** 所有参数都是可选且可为 null；编辑时 `attachments` 数组必须包含**编辑后应当保留的全部附件**（保留 + 新增），v10 起强制。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- **【官方】** `components` 是整体替换语义（传新数组即替换旧的组件树）；当消息带 `IS_COMPONENTS_V2` 时，编辑必须把 `content`/`poll` 置 `null`、`embeds`/`sticker_ids` 置 `[]`，否则 400。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- **【官方】** `flags` 只能改 `SUPPRESS_EMBEDS` 与 `IS_COMPONENTS_V2`，且 `IS_COMPONENTS_V2` 只能设不能取消；改 flags 时必须把之前已设的位一并带上。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- **【官方】** 组件限制：`custom_id` 1–100 字符且同一消息内唯一；button `label` ≤ 80 字符、`url` ≤ 512；传统组件顶层最多 5 个 action row、每行最多 5 个按钮；components v2 一条消息最多 40 个组件且必须带 `IS_COMPONENTS_V2`，此时 `content`/`embeds` 失效。[来源: https://docs.discord.com/developers/components/reference]
- **【官方】** 用 webhook 发消息时默认忽略 `components`，必须加 `?with_components=true`；非本人拥有的 webhook 只能用非交互式组件。[来源: https://docs.discord.com/developers/resources/webhook#execute-webhook] [来源: https://docs.discord.com/developers/components/using-message-components]
- **【推断】** "移除按钮"的正确做法是 PATCH 时传一个**不含该按钮**的 `components` 数组（整体替换），而不是去改单个按钮的字段——官方文档只说 `components` 可编辑并整体替换，没有"删除单个按钮"的专门字段。

---

# 二、社区与成熟 bot 的做法

## 2.1 回复该回到哪里

- **【社区】** 主流做法是**在用户提问的那个频道回复**（而不是开一个固定频道或私信），这样上下文天然在眼前；社区教程也强调"不要硬编码 channel ID，应按 guild 存状态"。[来源: https://moderngrindtech.com/discord-bot-development-services/]
- **【社区】** 另一种常见形态是 **thread-per-task**：每条提问开一个 thread，讨论与结果都留在 thread 里，频道只留索引；社区教程在实现"AI 助手接入 Discord"时直接采用 threaded replies 形式来"保持频道整洁"。[来源: https://ezyconn.com/ai-assistant-discord-bot/]
- **【社区】** 做个人助理/自用 bot 时，也有走"私聊 + 私频道"路线的：把 bot 的私信当作与 Agent 的对话面板，与他人频道隔离。[来源: https://dev.to/marcelloma/building-a-discord-bot-ai-3d1h]
- **【社区】** 同一篇设计复盘里的结论对我们很关键：**聊天机器人的留存最低**，用户更想要"立刻回答重复性问题"，也就是**把 Agent 能力包装成一个具体工作流**，而不是"一个能聊天的 bot"。[来源: https://dev.to/marcelloma/building-a-discord-bot-ai-3d1h]

## 2.2 长任务 bot 的常见交互

- **【社区】** 社区一致做法是：**先给一个即时回应（reaction 或一条短消息）表示收到**，然后**原地编辑同一条消息**更新进度，而不是持续刷屏新消息。[来源: https://godotengine.org/forum/topic/automation-of-discord-with-gdscript/90894]
- **【社区】** 同一份讨论里给出的原因是"发消息后触发通知"，因此更倾向用反应（reaction）或定时编辑同一条消息来表达状态。[来源: https://godotengine.org/forum/topic/automation-of-discord-with-gdscript/90894]
- **【社区】** 有项目明确采用"进度更新用编辑同一条消息"的方式实现"Discord 里的长时任务进度条"。[来源: https://blakul.com/blog/discord-bot/]
- **【社区】** 关于"编辑不触发推送"的实测：在 Discord 官方插件仓库的 issue 里，维护者确认**编辑已有消息不会给用户发推送通知**，只有新消息才会；因此"一条消息 + 多次编辑"是既能更新进度又不打扰用户的方案。[来源: https://github.com/anthropics/claude-plugins-official/issues/643]
- **【社区】** 同一 issue 里也提到：如果 bot 回复里带 @ 用户，用户会收到"ping"；不想打扰就不要 @。[来源: https://github.com/anthropics/claude-plugins-official/issues/643]

**【推断】** 对我们，长任务的默认形态应该是：一条"已受理"消息 → 同一 message id 上原地 PATCH 进度 → 终态时 PATCH 成结果（含按钮或附件）。这样天然满足"不会以为死了"（消息一直存在、状态可见）且"不吵"（编辑不推送）。

## 2.3 卡片 / 按钮的常见坑

- **【官方】** `custom_id` 1–100 字符、同一消息内唯一，官方说它"can be used flexibly to maintain state or pass through other important data"——即把"这次任务的 id"塞进 `custom_id` 是官方认可的用法。[来源: https://docs.discord.com/developers/components/reference#anatomy-of-a-component-custom-id]
- **【社区】** 常见坑：按钮点了没反应，多半是 `custom_id` 与处理逻辑没对上，或 handler 只认了 command 不认 `type: 3` 的 component 事件。[来源: https://ezyconn.com/ai-assistant-discord-bot/]
- **【社区】** 另一个常见坑是**过期**：交互 token 15 分钟过期，旧卡片上的按钮再点就没反应；社区做法是收到点击后立刻把按钮 `disabled: true` 或替换成静态文本。[来源: https://github.com/discordjs/discord.js/discussions/9394]
- **【官方】** 线程权限：线程里 `SEND_MESSAGES` **无效**，必须 `SEND_MESSAGES_IN_THREADS`；线程专属权限位是 `CREATE_PUBLIC_THREADS`、`CREATE_PRIVATE_THREADS`、`SEND_MESSAGES_IN_THREADS`。[来源: https://docs.discord.com/developers/topics/threads#permissions]
- **【官方】** 线程一般继承父频道权限；私有线程需要被邀请或拥有 `MANAGE_THREADS`。[来源: https://docs.discord.com/developers/topics/threads#permissions]

---

# 三、服务器与频道结构的主流做法

## 3.1 官方容量上限

- **【官方】** Discord 有服务器容量上限（Account Caps）：服务器频道数、每分类频道数、分类数、线程数等都有硬上限；官方同时说明线程有独立的服务器级上限。[来源: https://support.discord.com/hc/en-us/articles/360043497512]
- **【社区】** 社区整理的具体数字是：每个服务器 500 个频道、每个分类 50 个频道、每服务器 50 个分类、线程另算（不占频道数）。[来源: https://breakreach.me/discord.html]
- **【官方】** 分类本身最多包含 50 个频道（channel types 表里 `GUILD_CATEGORY` 的描述）。[来源: https://docs.discord.com/developers/resources/channel#channel-object-channel-types]

## 3.2 社区对"频道别太多"的建议

- **【官方】** Discord 官方 Support 中心有专门的服务器组织指南，核心思路是**用分类（Categories）把频道分组**，让成员能按用途找到频道、也能整体静音一组频道。[来源: https://support.discord.com/hc/en-us/articles/360047132851]
- **【社区】** 社区实践的共同点是：**频道按用途分而不是按项目无限细分**；一个频道承载一类事，讨论多的地方再开 thread；频道数量增长会同时带来"找不到"和"通知噪音"两个成本。[来源: https://moderngrindtech.com/discord-bot-development-services/] [来源: https://breakreach.me/discord.html]
- **【社区】** thread 的优点是**频道数量不膨胀 + 讨论集中**；缺点是**手机端 thread 列表会堆积**、旧 thread 需要手动归档、thread 里的内容不进频道搜索索引（社区层面反馈，官方文档未涉及）。[来源: https://ezyconn.com/ai-assistant-discord-bot/]

**【推断】** 单人自用场景下，"项目维度"不适合做成频道维度——因为一个人同时推进的项目数会变，频道一旦按项目建就必然膨胀；而"用途维度"（派活 / 汇报 / 拍板）是稳定的，正好对应 Discord 三档通知设置的划分方式。

---

# 四、交互形式设计（针对单人自用 Agent 平台）

前提：Discord 是手机上的指挥面——**派活、问答、状态查询、被拍板、收汇报、发图给 Agent 看**。以下判断基于上面的一手材料，标注为【推断】或【社区】。

## 4.1 频道怎么分：三种布局与代价

### 方案 A：单频道 + thread-per-task（推荐主形态）

```
#agent                 ← 唯一常驻频道，通知设成 Only @mentions
  └─ thread: 修复登录 bug #a1f3     ← 每个任务一条 thread，进度与结果都在里面
+ /agent ask "..."      → 在 #agent 里回一条消息 + 同一条 thread
+ /agent status         → 原地改这条消息
+ 按钮（批准/拒绝）      → 直接点，无需进入 thread
```

- 优点：**频道只有一个**（手机上好找）、**每个任务自带上下文**（thread 内聚）、不建新频道就不会有通知噪音；官方 API 完全支持（`POST /channels/{id}/threads` + `type: 11` 公开线程）。
- 代价：thread 列表会堆积，需要归档策略（官方支持 `auto_archive_duration` 60/1440/4320/10080 分钟）；**thread 里的进度更新不会推到手机通知**（编辑不推送），只有"开 thread 那条消息"和"最终结果"值得通知。
- 适用：多步骤、需要来回确认的任务。

### 方案 B：按用途分 2–3 个固定频道

```
#agent-in    派活 / 提问（通知：Only @mentions）
#agent-out   结果与汇报（通知：Only @mentions，重要条目再 @ 我）
#agent-ask   需要我拍板的（通知：All Messages 或 Only @mentions）
```

- 优点：**入口极简**（三个频道，图标点两下就进去）；"等我拍板"的东西集中在一个频道，**不会漏**——这是"拍板不能漏"要求的直接满足方式；通知可以按频道分档（官方三档模型）。
- 代价：任务上下文跨频道（问题在 #agent-in、进度在 #agent-out），**手机上要来回切**；多项目并行时 #agent-out 变成流水账。
- 适用：任务短、产出即结果。

### 方案 C：按项目分频道

```
#proj-musey   #proj-museloop   #proj-x
```

- 优点：项目内消息天然聚合；查历史直观。
- 代价：**项目数会变，频道数必然膨胀**（500 上限不是问题，但通知噪音和"找不到"是真问题）；跨项目状态查询要跨频道搜；一个人同时推进 3–5 个项目就已经很乱。
- 适用：项目长期固定且互不重叠。

**【推断】建议**：**B 为主干 + A 为例外**。固定 3 个频道承担"派活 / 汇报 / 拍板"的稳定分工（保证不漏、通知可分档），只有当单个任务需要多轮来回时才在 #agent-in 里开 thread，把后续讨论收进 thread。

## 4.2 需要 @ 与不需要 @ 的消息怎么分层

三层闸门，任意一层都能做到"不打扰"：

| 层 | 手段 | 官方依据 |
|---|---|---|
| 频道级 | 每个频道的通知设置：All Messages / Only @mentions / Nothing | 官方 Support 中心的三档模型（https://support.discord.com/hc/en-us/articles/215253258） |
| 消息级 | `SUPPRESS_NOTIFICATIONS`（1 << 12）：不推送，只留角标 | 官方 message flags 说明（https://docs.discord.com/developers/resources/message#message-object-message-flags） |
| 提及级 | `allowed_mentions`：控制谁能被解析成 mention；正文里还得真的写出 `@我` 才算 | 官方 allowed_mentions 说明（https://docs.discord.com/developers/resources/message#allowed-mentions-object） |

- **【官方】** 普通消息默认 `parse: ["users","roles","everyone"]`，也就是**默认允许 @everyone/@here 被解析**；interaction 与 webhook 只默认 `parse: ["users"]`。[来源: https://docs.discord.com/developers/resources/message#allowed-mentions-object-default-settings-for-allowed-mentions]
- **【推断】** bot 主动发消息时应该显式传 `allowed_mentions: {"parse": []}`（或按需只放自己的 id），避免正文里的 `@everyone` 被解析造成误 ping。
- **【推断】** 分层建议：**汇报类默认静音**（`SUPPRESS_NOTIFICATIONS`，只留角标）；**状态变化类只在关键节点 @ 我**（开始/完成/被阻塞）；**拍板类一定要 @ 我或放在专门频道**（保证不会漏）。
- **【社区】** 社区反馈的对应经验：回复里带 @ 用户会 ping 对方；不想打扰就别 @。[来源: https://github.com/anthropics/claude-plugins-official/issues/643]
- **【推断】** 手机推送是否真到达是三层叠加结果（mention 是否成立、是否被 SUPPRESS、用户对该频道的档位与手机静音），官方没有一页写全链路；所以**不能把"我 @ 了"当作"用户一定会被吵到"的保证，反过来也不能把"我没 @"当作"用户一定收不到"。**

## 4.3 长任务怎么交互，用户才不会以为死了

标准三段式（每一步都有官方机制支撑）：

1. **秒回 ACK**：interaction 用 type 4 回一条短消息（含"已受理 + 任务 id"），或用 reaction 表示收到。【官方】3 秒超时、15 分钟 token 有效期决定了 ACK 必须立刻做。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback]
2. **原地更新进度**：对同一条消息 PATCH 更新内容/embed/按钮（`PATCH /channels/{channel_id}/messages/{message_id}`）。【社区】编辑不触发推送，所以进度更新不吵；这是社区长任务 bot 的主流做法。[来源: https://github.com/anthropics/claude-plugins-official/issues/643] [来源: https://blakul.com/blog/discord-bot/]
3. **终态收尾**：PATCH 成最终结果——成功给结论、失败给错误与重试按钮、待拍板给按钮（并 `disabled` 掉旧选项或换成"已处理"）。【官方】`components` 整体替换可实现"移除按钮"。[来源: https://docs.discord.com/developers/resources/message#edit-message]

补充约束：

- **【官方】** 如果处理超过 3 秒又不想让用户看到"加载中"：组件场景用 type 6（`DEFERRED_UPDATE_MESSAGE`），命令场景用 type 5（`DEFERRED_CHANNEL_MESSAGE_WITH_SOURCE`，用户会看到加载态）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-interaction-callback-type]
- **【官方】** 15 分钟 token 过期后不能再 followup；长任务要保证**在 15 分钟内至少完成一次写回**（进度更新也算），否则只能另发新消息。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#followup-messages]
- **【推断】** 加一个"心跳式"进度更新节奏（例如每 2–3 分钟 PATCH 一次阶段进度 + 剩余时间），比"一次性静默 30 分钟再交付"更能让手机端用户安心——因为进度是原地可见的，不产生推送噪音。
- **【社区】** 社区做法也是"即时回应 + 编辑同一条消息"两段式，没有"每一步都发新消息"的做法。[来源: https://godotengine.org/forum/topic/automation-of-discord-with-gdscript/90894]

## 4.4 哪些能力不该做成 Discord 交互（应留在终端）

| 能力 | 为什么不该在 Discord 做 | 依据 |
|---|---|---|
| 大段日志、多文件 diff、长文本搬运 | 消息 2000 字符上限；embed 合计 6000 字符；手机上没法读也没法复制 | 【官方】https://docs.discord.com/developers/resources/message#create-message |
| 需要持续观察的实时流（tail -f、进度条式实时输出） | Discord 没有"流式追加"语义，只能反复 PATCH 同一条消息，成本高且无推送 | 【官方】只能靠 PATCH 整条替换 https://docs.discord.com/developers/resources/message#edit-message |
| 交互式 CLI / TUI 式审批、需要看上下文才能决策的流程 | 手机上做不了；官方也建议把复杂审批做成 modal 表单而不是自由文本 | 【官方】modal https://docs.discord.com/developers/components/using-modal-components |
| 精确到秒级的实时反馈（"改一个字符看看效果"） | Discord 的写入有速率限制与网络延迟，交互反馈链路太长 | 【官方】全局 50 req/s https://docs.discord.com/developers/topics/rate-limits |
| 需要复制粘贴多行内容 | 手机输入成本高，Discord 不适合做输入终端 | 【推断】 |
| 权限/密钥/环境变量等敏感内容的直接回显 | 消息内容会进历史、进通知预览 | 【推断】（工程常识，非官方规则） |

**【推断】** 划一条清晰的界线：**Discord 负责"决策与状态"，终端负责"执行与细节"**。Discord 上只做四件事——派活（slash command 触发）、查状态（一条可刷新的消息）、拍板（按钮）、收结果（一条终态消息 + 附件/链接）；所有中间过程回终端。

---

# 五、给我们的 8 条具体建议

1. **只申请最小权限，不勾 Administrator**。安装参数 `install_params` 里只给：`VIEW_CHANNEL` + `SEND_MESSAGES` + `READ_MESSAGE_HISTORY` + `EMBED_LINKS` + `ATTACH_FILES` + `USE_APPLICATION_COMMANDS` + `CREATE_PUBLIC_THREADS` + `SEND_MESSAGES_IN_THREADS`；scope 用 `["bot","applications.commands"]`。官方权限表和覆盖机制都支持细粒度，Administrator 的唯一好处是省事，代价是失去频道级管控且 token 泄露即全服权限。[官方]
2. **默认不开 `MESSAGE_CONTENT`，用 slash command + 右键消息（context menu）做入口**。官方明确说 message context menu command 会把完整消息对象（含正文）交给 bot，且"@ 了 bot 的消息"和"对 bot 消息的回复"也是免费例外——这三者足以覆盖"派活 + 读上下文 + 回填"；同时 `GUILD_PRESENCES` 永远不需要，`GUILD_MEMBERS` 只在按名字找成员时才需要。[官方]
3. **频道固定为 3 个（#agent-in / #agent-out / #agent-ask），thread 只在需要多轮确认时开**。频道数不膨胀是手机端"好找"的前提；拍板集中在 #agent-ask 保证不漏。[推断，基于官方频道上限 + 社区做法]
4. **通知分层落到三个闸门**：频道档位（#agent-out 设 Only @mentions，#agent-ask 保留提醒）、消息 flag（汇报用 `SUPPRESS_NOTIFICATIONS` 只留角标）、`allowed_mentions`（显式 `{"parse": []}` 防误 ping）。注意官方写明 allowed_mentions 不保证推送，最终由用户端档位和手机静音决定。[官方]
5. **长任务一律"一条消息 + 原地 PATCH"**：秒回 ACK（3 秒内）、每 2–3 分钟 PATCH 一次阶段进度、终态 PATCH 成结果并撤掉旧按钮。编辑不推送，所以进度更新零噪音；interaction token 15 分钟过期，保证 15 分钟内至少写回一次。[官方 + 社区]
6. **按钮只做"拍板"这一件事**：`custom_id` 统一编码成 `act:<task_id>:<action>`（≤100 字符、消息内唯一），点击后立即把按钮 `disabled: true`（用整体替换的 components 数组实现），过期 token（15 分钟）要有兜底文案。[官方]
7. **图片链路按"必须带 token 拉取"设计**：附件 CDN 直链无鉴权抓取已被社区大量报告 403，单文件按 20 MiB 上限设计，超过就转链接或先压缩。[社区 + 官方上传限制]
8. **命令注册用 guild 作用域 + 幂等 PUT**：`PUT /applications/{app_id}/guilds/{guild_id}/commands` 覆盖式注册，guild 命令官方保证立即可用（global 的传播时间官方没写数字，别依赖）。命令数量控制在 100 以内，必填参数排在可选参数之前。[官方]

---

## 附：本次未验证 / 存疑的点

- 全局命令的传播时间：官方文档未给出数值（社区常说的"1 小时"在当前官方文档中无出处）。
- "编辑消息不触发推送"：官方文档没有写这条，结论来自社区 issue（Discord 官方插件仓库维护者确认），本次未做实测。
- 附件 CDN 免鉴权可访问：官方文档未规定，实践中被大量报告 403。
- Discord 服务器具体容量数字（500 频道 / 50 分类 / 50 每分类）：官方 Support 有 Account Caps 页面，数字来自社区整理，未逐条比对官方页面。

