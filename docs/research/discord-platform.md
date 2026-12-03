# Discord 平台官方文档研究笔记

采集日期：2026-12-03。

来源说明：本笔记只引用 Discord 官方开发者文档。文档站点现为 `https://docs.discord.com/developers/...`，其内容由 Discord 官方仓库 `discord/discord-api-docs`（`main` 分支）生成（仓库 README 明确写明 "This repo contains the official Discord for Developers documentation, which can be viewed online HERE (https://docs.discord.com/developers/intro)"）。

标注约定：

- **文档写明**：官方文档原文可直接引用的字段、端点、限制。
- **推断**：官方文档没有直接写这句话，是我根据文档内容得出的结论，已逐条标出。
- 查不到的一律写「未在官方文档中找到」，不做补充猜测。

---

## 1. Gateway 连接

### 1.1 WebSocket URL

- 连接前调用 `GET /gateway`（无需鉴权）或 `GET /gateway/bot`（需 bot token），取响应里的 `url` 字段作为 WSS 地址。`GET /gateway` 响应示例为 `{"url": "wss://gateway.discord.gg/"}`；`GET /gateway/bot` 额外返回 `shards`（推荐分片数）与 `session_start_limit`。[来源: https://docs.discord.com/developers/events/gateway#get-gateway] [来源: https://docs.discord.com/developers/events/gateway#get-gateway-bot]
- 文档给出的连接示例：`wss://gateway.discord.gg/?v=10&encoding=json`。[来源: https://docs.discord.com/developers/events/gateway#connecting]
- Gateway URL 的 query 参数只有三个（文档写明）：
  | 字段 | 说明 |
  |---|---|
  | `v` | 使用的 API 版本号 |
  | `encoding` | 收包编码，`json` 或 `etf` |
  | `compress` | 可选，传输压缩，`zlib-stream` 或 `zstd-stream` |

  [来源: https://docs.discord.com/developers/events/gateway#connecting-gateway-url-query-string-params]
- **鉴权**：token 不放在 URL query 里，而是放在 `IDENTIFY` payload 的 `d.token` 字段。[来源: https://docs.discord.com/developers/events/gateway-events#identify-identify-structure]
  - 推断：`?token=xxx` 这种写法未在官方文档中找到，不要依赖。

### 1.2 Identify payload

文档写明的 `IDENTIFY` 结构（op = 2）：[来源: https://docs.discord.com/developers/events/gateway-events#identify-identify-structure]

| 字段 | 类型 | 说明 |
|---|---|---|
| `token` | string | 鉴权 token |
| `properties` | object | 连接属性，见下 |
| `compress?` | boolean | 是否支持包压缩，默认 false |
| `large_threshold?` | integer | 50–250，超过后不再下发离线成员，默认 50 |
| `shard?` | [shard_id, num_shards] | 分片标识 |
| `presence?` | update presence 对象 | 初始 presence |
| `intents` | integer | 位掩码，见第 2 节 |
| `capabilities?` | integer | 位掩码，文档写明 "There are currently no capabilities available to modify gateway behavior" |

`properties` 含 `os`、`browser`、`device`（均为 string；`browser`/`device` 是你的库名和版本）。旧写法 `$browser`/`$device` 已废弃但仍可用，推荐改用无前缀字段。[来源: https://docs.discord.com/developers/events/gateway-events#identify-identify-connection-properties]

官方给出的完整示例（注意 `presence` 结构）：[来源: https://docs.discord.com/developers/events/gateway-events#identify-example-identify]

```json
{
  "op": 2,
  "d": {
    "token": "my_token",
    "properties": { "os": "linux", "browser": "disco", "device": "disco" },
    "compress": true,
    "large_threshold": 250,
    "shard": [0, 1],
    "presence": {
      "activities": [{ "name": "Cards Against Humanity", "type": 0 }],
      "status": "dnd",
      "since": 91879201,
      "afk": false
    },
    "intents": 5
  }
}
```

`presence` 结构与 [Update Presence](https://docs.discord.com/developers/events/gateway-events#update-presence) 相同（activities / status / since / afk）。[来源: https://docs.discord.com/developers/events/gateway-events#identify-identify-structure]

### 1.3 心跳

- 连接后服务端先发 `Hello`（op = 10），`d.heartbeat_interval` 为毫秒数，示例 `45000`。[来源: https://docs.discord.com/developers/events/gateway#hello-event]
- 首个心跳：等待 `heartbeat_interval * jitter` 后发送，`jitter` 是 0 到 1 之间的随机值；之后每 `heartbeat_interval` 毫秒发一次。[来源: https://docs.discord.com/developers/events/gateway#heartbeat-interval]
- 心跳的 `d` 字段是最后一个收到的 dispatch 的 `s`（序列号）；还没收到任何事件时传 `null`。[来源: https://docs.discord.com/developers/events/gateway#heartbeat-interval]
- 每次心跳服务端回 `Heartbeat ACK`（op = 11）。文档写明：如果在两次心跳之间没收到 ACK，说明连接已 "zombied"，客户端应立即用除 `1000`/`1001` 以外的关闭码断开，然后重连并尝试 Resume。[来源: https://docs.discord.com/developers/events/gateway#heartbeat-interval]
- 服务端也可能主动发 `Heartbeat`（op = 1）要求立刻回一个心跳。[来源: https://docs.discord.com/developers/events/gateway#heartbeat-requests]

### 1.4 关闭码与重连策略

文档写明的 Gateway close codes（`Reconnect` 列为官方给出的"是否可重连"建议）：[来源: https://docs.discord.com/developers/topics/opcodes-and-status-codes#gateway-gateway-close-event-codes]

| Code | 含义 | 官方 Reconnect 建议 |
|---|---|---|
| 4000 | Unknown error | true |
| 4001 | Unknown opcode | true |
| 4002 | Decode error | true |
| 4003 | Not authenticated | true |
| 4004 | Authentication failed（token 不对） | false |
| 4005 | Already authenticated | true |
| 4007 | Invalid `seq` | true |
| 4008 | Rate limited | true |
| 4009 | Session timed out | true |
| 4010 | Invalid shard | false |
| 4011 | Sharding required | false |
| 4012 | Invalid API version | false |
| 4013 | Invalid intent(s) | false |
| 4014 | Disallowed intent(s)（privileged intent 未开/未获批） | false |

- 文档写明：主动用 `1000` 或 `1001` 关闭会让 session 失效、bot 显示离线；直接断 TCP 或用其它关闭码，session 会在几分钟后超时（这段超时窗口可用于 Resume）。[来源: https://docs.discord.com/developers/events/gateway#initiating-a-disconnect]
- 文档写明：不能用 `1000`/`1001` 关闭的情况（ zombied 连接）要用别的关闭码，以便 Resume。[来源: https://docs.discord.com/developers/events/gateway#heartbeat-interval]

### 1.5 Resume / Invalid Session

- 应尝试 Resume 的四种情形：收到 `Reconnect`（op = 7）；被可重连的关闭码断开；断开但没收到任何关闭码；收到 `Invalid Session`（op = 9）且 `d` 为 `true`。[来源: https://docs.discord.com/developers/events/gateway#resuming]
- Resume 需要三个值：`Ready` 里的 `session_id`、`Ready` 里的 `resume_gateway_url`、断线前最后一个 dispatch 的 `s`（序列号）。[来源: https://docs.discord.com/developers/events/gateway#preparing-to-resume]
- Resume 时必须用 `resume_gateway_url` 而不是初始 URL，且 query 参数（版本、编码）保持一致；文档写明不使用 `resume_gateway_url` 会出现异常高的断线率。[来源: https://docs.discord.com/developers/events/gateway#preparing-to-resume]
- Resume payload（op = 6）：`{"op": 6, "d": {"token": "...", "session_id": "...", "seq": 1337}}`；Resume 后不需要再发 Identify。[来源: https://docs.discord.com/developers/events/gateway-events#resume-example-resume]
- 收到 `Invalid Session` 且 `d` 为 `false`（文档写明 "which is most of the time"）时：断开，改用缓存的 `GET /gateway` / `GET /gateway/bot` URL 新建连接，重新 Identify。[来源: https://docs.discord.com/developers/events/gateway#preparing-to-resume]
- 文档写明：`IDENTIFY` 在 24 小时内全局（跨所有分片）最多 1000 次，`RESUME` 不计入；超限会终止所有 session、重置 bot token 并给所有者发邮件。[来源: https://docs.discord.com/developers/events/gateway#identifying]
- 文档写明：并发受 `session_start_limit.max_concurrency` 限制，超出会收到 `Invalid Session`（op = 9）。[来源: https://docs.discord.com/developers/events/gateway#identifying]

---

## 2. Intents

### 2.1 基础规则（文档写明）

- intents 是 Identify 时 `intents` 参数里的位掩码；不指定某个 intent，就收不到与它关联的任何 Gateway 事件。[来源: https://docs.discord.com/developers/events/gateway#gateway-intents]
- 文档写明："Any events *not* listed means it's not associated with an intent and will always be sent to your app."——即不在任何 intent 列表里的事件（例如 `INTERACTION_CREATE`）无条件下发，不需要 intent。[来源: https://docs.discord.com/developers/events/gateway#list-of-intents]
- v8 起 intents 必须显式指定；v6 可选。[来源: https://docs.discord.com/developers/events/gateway#gateway-intents]

### 2.2 Privileged intents

文档写明当前只有三个 privileged intent，需在 Developer Portal 的 Bot 页 "Privileged Gateway Intents" 开关里打开：[来源: https://docs.discord.com/developers/events/gateway#privileged-intents]

- `GUILD_PRESENCES`
- `GUILD_MEMBERS`
- `MESSAGE_CONTENT`

- 未在后台开启就传该 intent → 连接以 `4014` 关闭；传了非法 intent 值 → `4013`。[来源: https://docs.discord.com/developers/events/gateway#gateway-intents]
- 可见用户数超过 10,000 的 app 需要提交 privileged intent 审核；通过验证（verification）的 app 也必须先获批才能使用。[来源: https://docs.discord.com/developers/events/gateway#privileged-intent-access-review] [来源: https://docs.discord.com/developers/events/gateway#privileged-intents]

### 2.3 各 intent 影响的事件（文档写明的 intent → 事件映射节选）

来源：https://docs.discord.com/developers/events/gateway#list-of-intents

| Intent | 位 | 影响的事件 |
|---|---|---|
| `GUILDS` | 1 << 0 | `GUILD_CREATE/UPDATE/DELETE`、`GUILD_ROLE_*`、`CHANNEL_CREATE/UPDATE/DELETE`、`CHANNEL_PINS_UPDATE`、`THREAD_*`、`STAGE_INSTANCE_*`、`VOICE_CHANNEL_*` |
| `GUILD_MEMBERS` | 1 << 1（privileged） | `GUILD_MEMBER_ADD/UPDATE/REMOVE`、`THREAD_MEMBERS_UPDATE` |
| `GUILD_MODERATION` | 1 << 2 | `GUILD_AUDIT_LOG_ENTRY_CREATE`、`GUILD_BAN_ADD/REMOVE` |
| `GUILD_EXPRESSIONS` | 1 << 3 | `GUILD_EMOJIS_UPDATE`、`GUILD_STICKERS_UPDATE`、`GUILD_SOUNDBOARD_*` |
| `GUILD_INTEGRATIONS` | 1 << 4 | `GUILD_INTEGRATIONS_UPDATE`、`INTEGRATION_*` |
| `GUILD_WEBHOOKS` | 1 << 5 | `WEBHOOKS_UPDATE` |
| `GUILD_INVITES` | 1 << 6 | `INVITE_CREATE/DELETE` |
| `GUILD_VOICE_STATES` | 1 << 7 | `VOICE_CHANNEL_EFFECT_SEND`、`VOICE_STATE_UPDATE` |
| `GUILD_PRESENCES` | 1 << 8（privileged） | `PRESENCE_UPDATE` |
| `GUILD_MESSAGES` | 1 << 9 | `MESSAGE_CREATE/UPDATE/DELETE`、`MESSAGE_DELETE_BULK` |
| `GUILD_MESSAGE_REACTIONS` | 1 << 10 | `MESSAGE_REACTION_*` |
| `GUILD_MESSAGE_TYPING` | 1 << 11 | `TYPING_START` |
| `DIRECT_MESSAGES` | 1 << 12 | `MESSAGE_CREATE/UPDATE/DELETE`、`CHANNEL_PINS_UPDATE`（DM） |
| `DIRECT_MESSAGE_REACTIONS` | 1 << 13 | DM 的 `MESSAGE_REACTION_*` |
| `DIRECT_MESSAGE_TYPING` | 1 << 14 | DM 的 `TYPING_START` |
| `MESSAGE_CONTENT` | 1 << 15（privileged） | 不对应具体事件，影响消息内容字段的可见性 |
| `GUILD_SCHEDULED_EVENTS` | 1 << 16 | `GUILD_SCHEDULED_EVENT_*` |
| `AUTO_MODERATION_CONFIGURATION` | 1 << 20 | `AUTO_MODERATION_RULE_*` |
| `AUTO_MODERATION_EXECUTION` | 1 << 21 | `AUTO_MODERATION_ACTION_EXECUTION` |
| `GUILD_MESSAGE_POLLS` | 1 << 24 | `MESSAGE_POLL_VOTE_ADD/REMOVE` |
| `DIRECT_MESSAGE_POLLS` | 1 << 25 | DM 的 `MESSAGE_POLL_VOTE_*` |

补充（文档写明）：

- `GUILD_PRESENCES` / `GUILD_MEMBERS` 相关事件在所有 API 版本默认关闭。[来源: https://docs.discord.com/developers/events/gateway#list-of-intents]
- `Guild Member Update` 无论是否设置 `GUILD_MEMBERS` 都会为当前用户下发。[来源: https://docs.discord.com/developers/events/gateway#caveats]
- HTTP 端点也受 privileged intent 限制（例如 `List Guild Members` 需要 `GUILD_MEMBERS`），且这种限制与 Gateway 的 `intents` 参数相互独立。[来源: https://docs.discord.com/developers/events/gateway#http-restrictions]

### 2.4 `INTERACTION_CREATE` 是否需要 intent

- 文档写明：`INTERACTION_CREATE` 在 "Sent when a user uses an Application Command or Message Component" 处定义，且它不在任何 intent 的事件映射表里；按文档规则，不与 intent 关联的事件「总会下发」。因此按钮点击与斜杠命令的 interaction 到达**不需要**任何 intent。[来源: https://docs.discord.com/developers/events/gateway-events#interaction-create] [来源: https://docs.discord.com/developers/events/gateway#list-of-intents]
- 推断：唯一和内容相关的潜在限制是 interaction 里引用的 `message` 对象——若要拿到原消息的 `content`，消息内容字段受 `MESSAGE_CONTENT` 约束（见下）。

### 2.5 `MESSAGE_CONTENT` 什么时候必须开

文档写明（[来源: https://docs.discord.com/developers/events/gateway#message-content-intent]）：

- `MESSAGE_CONTENT` 不对应任何 Gateway 事件，而是决定消息内容类字段能否拿到：`content`、`embeds`、`attachments`、`components`、`poll`。
- 没开该 intent 的 app 收到这些字段时是空值，以下例外除外：
  - app 自己发的消息；
  - 与 app 的 DM；
  - 消息中 **@ 了 app** 的内容；
  - 对该消息使用 message context menu command 的内容。
- 消息对象字段处也重复了同一条警告。[来源: https://docs.discord.com/developers/resources/message#message-object]
- `Search Guild Messages` 端点明确写了 "This endpoint is restricted according to whether the `MESSAGE_CONTENT` Privileged Intent is enabled"。[来源: https://docs.discord.com/developers/resources/message#search-guild-messages]
- 推断：`GET /channels/{channel_id}/messages`（读历史）文档只要求 `VIEW_CHANNEL` + `READ_MESSAGE_HISTORY`，没有写 `MESSAGE_CONTENT` 限制，因此用 REST 拉历史通常不受该 intent 影响；但这是从"文档未标注限制"推出的，官方没有一句话明确说明 "REST 读历史不需要 MESSAGE_CONTENT"。

---

## 3. REST 常用端点

Base URL：`https://discord.com/api/v{version_number}`（当前 `v10`）。[来源: https://docs.discord.com/developers/reference#api-versioning]

鉴权头：`Authorization: Bot <token>`（bot token）、`Authorization: Bearer <token>`（OAuth2）、`Authorization: Basic <base64(client_id:client_secret)>`（仅 OAuth2 token 端点）。[来源: https://docs.discord.com/developers/reference#authentication]
必须带合法 `User-Agent`，格式 `DiscordBot ($url, $versionNumber)`；缺失可能被 Cloudflare 拦截。必须带 `Content-Type`（`application/json` / `application/x-www-form-urlencoded` / `multipart/form-data`），否则报 `50035`。[来源: https://docs.discord.com/developers/reference#http-api]

### 3.1 发带按钮的消息

`POST /channels/{channel_id}/messages`

body 关键字段：[来源: https://docs.discord.com/developers/resources/message#create-message]

| 字段 | 说明 |
|---|---|
| `content` | 文本，最多 2000 字符 |
| `embeds` | 最多 10 个 rich embed |
| `components` | 组件数组（按钮要放在 action row 里） |
| `allowed_mentions` | 控制谁能被 @ |
| `flags` | 位掩码，`IS_COMPONENTS_V2` = `1 << 15` = 32768 |
| `tts` / `sticker_ids` / `files[n]` / `poll` / `nonce` | 其它可选字段 |

文档写明的限制：在 guild 频道发消息要求当前用户有 `SEND_MESSAGES`；`tts=true` 需要 `SEND_TTS_MESSAGES`；回复消息需要 `READ_MESSAGE_HISTORY`；单次请求最大 25 MiB。[来源: https://docs.discord.com/developers/resources/message#create-message-limitations]

按钮 payload（type = 2）：[来源: https://docs.discord.com/developers/components/reference#button]

| 字段 | 说明 |
|---|---|
| `type` | `2` |
| `style` | 1 Primary / 2 Secondary / 3 Success / 4 Danger / 5 Link / 6 Premium |
| `label` | 按钮文字，最多 80 字符 |
| `custom_id` | 开发者自定义 ID，1–100 字符；非 link/premium 按钮**必须**有 |
| `emoji` | 可选，`{name, id, animated}` |
| `url` | link 按钮必填，最多 512 字符 |
| `disabled` | 默认 false |

`action row`（type = 1）：`components` 数组最多 5 个 button，或 1 个 select。[来源: https://docs.discord.com/developers/components/reference#action-row]

官方示例（注意 `custom_id` 与 `style`）：[来源: https://docs.discord.com/developers/components/reference#action-row-examples]

```jsonc
{
  "flags": 32768,
  "components": [
    {
      "type": 1,
      "components": [
        { "type": 2, "custom_id": "click_yes", "label": "Accept", "style": 1 },
        { "type": 2, "label": "Learn More", "style": 5, "url": "http://example.com/" },
        { "type": 2, "custom_id": "click_no", "label": "Decline", "style": 4 }
      ]
    }
  ]
}
```

### 3.2 编辑已有消息 / 能不能改按钮

`PATCH /channels/{channel_id}/messages/{message_id}`

- 文档写明：`content`、`embeds`、`flags`、`components` 由**原消息作者**编辑；其他人只能改 `flags`，且需要有该频道的 `MANAGE_MESSAGES` 权限。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- 所以：**按钮可以改**，但只有原消息作者（或有 `MANAGE_MESSAGES` 的情况下按文档只允许改 `flags`）能改。bot 自己发的卡片，bot 是原消息作者，可以自由替换 `components`。
- body 字段：`content`、`embeds`、`flags`（只允许 `SUPPRESS_EMBEDS`、`IS_COMPONENTS_V2`）、`allowed_mentions`、`components`、`files[n]`、`attachments`。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- 注意：文档写明 API v10 起 `attachments` 必须包含编辑后要保留的**全部**附件（保留的 + 新增的）。[来源: https://docs.discord.com/developers/resources/message#edit-message]
- 注意：若消息带 `IS_COMPONENTS_V2`，编辑时必须把 `content`/`poll` 置 `null`、`embeds`/`sticker_ids` 置 `[]`，否则 400。[来源: https://docs.discord.com/developers/resources/message#edit-message]

### 3.3 用 interaction 的 token 编辑原消息

两条不同路径，注意区分：

- Interaction 专用：`PATCH /webhooks/{application_id}/{interaction_token}/messages/@original`（编辑首次响应）、`DELETE` 同路径（删除）、`POST /webhooks/{application_id}/{interaction_token}`（发 followup）、`PATCH /webhooks/{application_id}/{interaction_token}/messages/{message_id}`（编辑 followup）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#followup-messages]
  - 注意这里的第一个路径段是 **application id**，不是 webhook id。
- 普通 webhook：`PATCH /webhooks/{webhook_id}/{webhook_token}/messages/{message_id}`（编辑该 webhook token 发出的消息）、`POST /webhooks/{webhook_id}/{webhook_token}`（执行 webhook）。[来源: https://docs.discord.com/developers/resources/webhook#edit-webhook-message] [来源: https://docs.discord.com/developers/resources/webhook#execute-webhook]

### 3.4 创建分类 / 在分类下建频道

- 文档写明：**没有独立的"创建分类"端点**。分类是用 `POST /guilds/{guild_id}/channels` 传 `type = 4`（`GUILD_CATEGORY`）创建的。[来源: https://docs.discord.com/developers/resources/guild#create-guild-channel] [来源: https://docs.discord.com/developers/resources/channel#channel-object-channel-types]
- 同一个端点也用于在分类下建频道：传 `parent_id`（父分类 id）。[来源: https://docs.discord.com/developers/resources/guild#create-guild-channel]

`POST /guilds/{guild_id}/channels` 关键 body 字段：[来源: https://docs.discord.com/developers/resources/guild#create-guild-channel]

| 字段 | 说明 |
|---|---|
| `name` | 频道名，1–100 字符（必填） |
| `type` | 频道类型，`4` = 分类，`0` = 文字频道 |
| `parent_id` | 父分类 id |
| `topic` | 话题，0–1024 字符 |
| `permission_overwrites` | 权限覆盖数组（partial overwrite 对象） |
| `position` | 排序位置 |
| `nsfw` | 年龄限制 |
| `rate_limit_per_user` | 慢速模式秒数 0–21600 |
| `default_auto_archive_duration` | 新线程默认归档时长（分钟） |

- 权限要求：文档写明创建频道需要 `MANAGE_CHANNELS`；设置 permission overwrites 时，只能允许/拒绝你自己在 guild 中拥有的权限；只有 guild 管理员才能在频道里设置 `MANAGE_ROLES`。[来源: https://docs.discord.com/developers/resources/guild#create-guild-channel]
- `permission_overwrites` 的元素结构（overwrite 对象）：`id`（role 或 user id）、`type`（0 = role，1 = member）、`allow`（位集合字符串）、`deny`（位集合字符串）。[来源: https://docs.discord.com/developers/resources/channel#overwrite-object]
- 单独改某个角色/成员在频道的覆盖：`PUT /channels/{channel_id}/permissions/{overwrite_id}`，body `{allow, deny, type}`，需要 `MANAGE_ROLES`；成功返回 204。[来源: https://docs.discord.com/developers/resources/channel#edit-channel-permissions]

### 3.5 获取 bot 所在服务器 / 频道列表

- `GET /users/@me/guilds`：返回当前用户加入的 partial guild 列表；文档写明默认返回 200 个 guild（普通用户能加入的上限），因此集成场景无需分页。[来源: https://docs.discord.com/developers/resources/user#get-current-user-guilds]
- `GET /guilds/{guild_id}/channels`：返回 guild 的频道列表，不包含 threads；**会省略 bot 没有查看权限的频道**（`VIEW_CHANNEL`）。[来源: https://docs.discord.com/developers/resources/guild#get-guild-channels]
- 补充（文档写明）：线程要另外用 `GET /guilds/{guild_id}/threads/active` 或 `GET /channels/{channel_id}/threads/archived/public` 等端点枚举。[来源: https://docs.discord.com/developers/topics/threads#enumerating-threads]

### 3.6 权限位整数值

来源：https://docs.discord.com/developers/topics/permissions#permissions-bitwise-permission-flags

文档写明：v8 起所有权限都序列化为字符串（`permissions`、`allow`、`deny`），建议用 Big Integer 解析；总权限值由各权限位按位或得到。[来源: https://docs.discord.com/developers/topics/permissions]

| 权限 | 十六进制 | 位 | 十进制 |
|---|---|---|---|
| `CREATE_INSTANT_INVITE` | `0x1` | 1 << 0 | 1 |
| `ADMINISTRATOR` | `0x8` | 1 << 3 | 8 |
| `MANAGE_CHANNELS` | `0x10` | 1 << 4 | 16 |
| `VIEW_CHANNEL` | `0x400` | 1 << 10 | 1024 |
| `SEND_MESSAGES` | `0x800` | 1 << 11 | 2048 |
| `MANAGE_MESSAGES` | `0x2000` | 1 << 13 | 8192 |
| `EMBED_LINKS` | `0x4000` | 1 << 14 | 16384 |
| `ATTACH_FILES` | `0x8000` | 1 << 15 | 32768 |
| `READ_MESSAGE_HISTORY` | `0x10000` | 1 << 16 | 65536 |
| `MENTION_EVERYONE` | `0x20000` | 1 << 17 | 131072 |
| `USE_EXTERNAL_EMOJIS` | `0x40000` | 1 << 18 | 262144 |
| `MANAGE_ROLES` | `0x10000000` | 1 << 28 | 268435456 |
| `MANAGE_WEBHOOKS` | `0x20000000` | 1 << 29 | 536870912 |
| `USE_APPLICATION_COMMANDS` | `0x80000000` | 1 << 31 | 2147483648 |
| `MANAGE_THREADS` | `0x400000000` | 1 << 34 | 17179869184 |
| `CREATE_PUBLIC_THREADS` | `0x8000000000` | 1 << 35 | 34359738368 |
| `CREATE_PRIVATE_THREADS` | `0x1000000000` | 1 << 36 | 68719476736 |
| `SEND_MESSAGES_IN_THREADS` | `0x4000000000` | 1 << 38 | 274877906944 |

十进制为上表十六进制/位值的换算（`1 << n`），官方文档给出的是十六进制与位表达式。

权限生效顺序（文档写明的 8 步层级）：@everyone 的 guild 级基础权限 → 角色给的 guild 级权限 → @everyone 的 deny 覆盖 → @everyone 的 allow 覆盖 → 角色 deny 覆盖 → 角色 allow 覆盖 → 成员 deny 覆盖 → 成员 allow 覆盖。`ADMINISTRATOR` 直接绕过所有覆盖。[来源: https://docs.discord.com/developers/topics/permissions#permission-overwrites]

### 3.7 生成分类 / 频道邀请链接需要的权限

- 文档写明：创建频道邀请 `POST /channels/{channel_id}/invites` 需要 `CREATE_INSTANT_INVITE` 权限；只能用于 guild 频道；即使不传参数也要发一个空 JSON `{}`。[来源: https://docs.discord.com/developers/resources/channel#create-channel-invite]
- 邀请对象里有 `code` 字段（"the invite code (unique ID)"），拼上 `https://discord.gg/{code}` 即为邀请链接。[来源: https://docs.discord.com/developers/resources/invite#invite-object]
- 推断：分类本身没有邀请端点（官方只提供 channel 级 Create Channel Invite），要分享分类，实际做法是分享其下某个频道的邀请链接。
- 推断：一个 bot 要能在某个频道发卡片并被普通成员看到，至少需要 `VIEW_CHANNEL` + `SEND_MESSAGES`（+ `READ_MESSAGE_HISTORY` 才能读历史，+ `EMBED_LINKS` 才能让链接被展开成 embed，+ `USE_APPLICATION_COMMANDS` 才能用斜杠命令）。这几项在官方文档里是分散写在各端点的权限要求里的，组合关系是推断。

---

## 4. Interaction 载荷

### 4.1 Interaction 结构（文档写明）

来源：https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-structure

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | snowflake | interaction 的 id |
| `application_id` | snowflake | 对应的应用 id |
| `type` | integer | interaction 类型 |
| `data` | interaction data | 命令/组件/modal 的载荷（`PING` 除外） |
| `guild` / `guild_id` | partial guild / snowflake | 所在服务器 |
| `channel` / `channel_id` | partial channel / snowflake | 所在频道 |
| `member` | guild member 对象 | 在服务器中触发时存在 |
| `user` | user 对象 | 在 DM 中触发时存在 |
| `token` | string | 用于响应本次 interaction 的 token |
| `version` | integer | 只读，恒为 1 |
| `message` | message 对象 | 组件/modal 触发时，组件所在的消息 |
| `app_permissions` | string | app 在触发点的权限位集合（字符串） |
| `locale` / `guild_locale` | string | 语言 |
| `entitlements` | entitlement 数组 | 付费相关 |
| `context` | integer | 触发上下文（0 = GUILD，1 = BOT_DM，2 = PRIVATE_CHANNEL） |
| `attachment_size_limit` | integer | 附件大小上限（字节） |

`type` 取值：`PING=1`、`APPLICATION_COMMAND=2`、`MESSAGE_COMPONENT=3`、`APPLICATION_COMMAND_AUTOCOMPLETE=4`、`MODAL_SUBMIT=5`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-type]

### 4.2 按钮点击的 payload

- `type` = `3`（`MESSAGE_COMPONENT`）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-type]
- `data` 为 Message Component Data Structure，字段：`custom_id`（按钮的 custom_id）、`component_type`（按钮为 `2`）、`values`（仅 select 菜单有）、`resolved`（select 解析出的实体）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-message-component-data-structure]
- 官方示例：[来源: https://docs.discord.com/developers/components/reference#button-examples]

```jsonc
{
  "type": 3,            // InteractionType.MESSAGE_COMPONENT
  "id": "...",
  "token": "...",
  "guild_id": "...",
  "channel_id": "...",
  "member": { "user": { "id": "..." } },
  "message": { "id": "..." },
  "data": { "component_type": 2, "id": 2, "custom_id": "click_me" }
}
```

- 文档写明：`member` 在服务器内触发时给出，`user` 在 DM 中触发时给出。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-structure]
- 文档写明：组件交互的 `message` 字段是组件所依附的消息。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-structure]

### 4.3 斜杠命令 interaction 的字段差异

- `type` = `2`（`APPLICATION_COMMAND`），`data` 为 Application Command Data Structure：`id`、`name`、`type`、`resolved`（已转换的 user/role/channel/attachment）、`options`（参数）、`guild_id`（命令注册到的服务器）、`target_id`（user/message context menu 的目标）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-application-command-data-structure]
- 与按钮点击相比：斜杠命令**没有** `data.custom_id`（那是组件才有的），参数放在 `data.options`；按钮点击则**没有** `data.options`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-data]
- 推断：因此客户端判断交互类型时，先看顶层 `type`（2 = 命令，3 = 组件），再按类型解析 `data`，不要试图共用一套解析逻辑。

### 4.4 ACK 方式与延迟 ACK

- 响应 interaction = 一次 webhook 请求：`POST /interactions/{interaction_id}/{interaction_token}/callback`，body 是 Interaction Response 对象（`type` + 可选 `data`）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback]
- 文档写明：如果 interaction 是通过 Gateway 收到的，**必须**用 HTTP 响应，不能在 Gateway 上回。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback]
- 交互响应 `type` 取值（文档写明）：[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-interaction-callback-type]

| type | 名称 | 用途 |
|---|---|---|
| 1 | PONG | ACK 一个 PING |
| 4 | CHANNEL_MESSAGE_WITH_SOURCE | 用消息回应（立即回复） |
| 5 | DEFERRED_CHANNEL_MESSAGE_WITH_SOURCE | ACK 后稍后再编辑，用户看到"加载中" |
| 6 | DEFERRED_UPDATE_MESSAGE | 组件专用：ACK 后编辑原消息，用户看不到加载状态 |
| 7 | UPDATE_MESSAGE | 组件专用：直接编辑组件所在的消息 |
| 8 | APPLICATION_COMMAND_AUTOCOMPLETE_RESULT | autocomplete 结果（最多 25 个 choice） |
| 9 | MODAL | 弹出 modal |
| 10 | PREMIUM_REQUIRED | 已废弃 |
| 12 | LAUNCH_ACTIVITY | 启动 Activity |

- type 4 的 `data` 支持：`tts`、`content`、`embeds`（最多 10 个）、`allowed_mentions`、`flags`（可设 `SUPPRESS_EMBEDS`、`EPHEMERAL`、`IS_COMPONENTS_V2`、`IS_VOICE_MESSAGE`、`SUPPRESS_NOTIFICATIONS`）、`components`、`attachments`、`poll`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-interaction-callback-data-structure]
- 若用 type 5，`flags` 里只允许 `EPHEMERAL`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-interaction-callback-data-structure]

### 4.5 interaction token 有效期

- 文档写明：**interaction token 有效期是 15 分钟**；必须在收到事件后 **3 秒内**发出首次响应，超过 3 秒 token 会失效。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback]
- 文档在 Followup Messages 一节再次写明 "Interaction tokens are valid for 15 minutes, meaning you can respond to an interaction within that amount of time."[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#followup-messages]
- 「token 有效期 3 小时」的说法**未在官方文档中找到**；当前官方文档写的是 15 分钟。（3 小时是历史/社区流传的说法，官方文档并未采用。）
- 文档写明：用户安装型 app 且未安装到服务器的 interaction，最多只能发 5 条 followup 消息。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#create-followup-message]

---

## 5. 限制

| 项目 | 限制 | 来源 |
|---|---|---|
| 消息内容长度 | 最多 2000 字符 | https://docs.discord.com/developers/resources/message#create-message |
| embed 数量 | 一条消息最多 10 个 rich embed | https://docs.discord.com/developers/resources/message#create-message |
| embed 总长度 | 所有 embed 的 `title`/`description`/`field.name`/`field.value`/`footer.text`/`author.name` 合计不超过 6000 字符，超出返回 Bad Request | https://docs.discord.com/developers/resources/message#embed-object-embed-limits |
| embed 单字段 | title 256 / description 4096 / fields ≤ 25 / field.name 256 / field.value 1024 / footer.text 2048 / author.name 256 | https://docs.discord.com/developers/resources/message#embed-object-embed-limits |
| `custom_id` 长度 | 1–100 字符，且同一消息内必须唯一 | https://docs.discord.com/developers/components/reference#anatomy-of-a-component-custom-id |
| button `label` | 最多 80 字符（按钮文案设计建议：无图标 38 字符、带图标 34 字符） | https://docs.discord.com/developers/components/reference#button 、 https://docs.discord.com/developers/components/reference#button-design-guidelines-general-button-content |
| button `url` | 最多 512 字符 | https://docs.discord.com/developers/components/reference#button |
| 传统（legacy）组件 | 顶层最多 5 个 action row，每个 action row 最多 5 个 button | https://docs.discord.com/developers/components/reference#legacy-message-component-behavior 、 https://docs.discord.com/developers/components/reference#action-row |
| Components V2 | 一条消息最多 40 个组件；必须带 `IS_COMPONENTS_V2`（32768）；此时 `content`/`embeds` 不再生效，要改用 Text Display 等组件 | https://docs.discord.com/developers/components/reference（"Messages allow up to 40 total components"） |
| 频道名 / 分类名 | 1–100 字符 | https://docs.discord.com/developers/resources/channel#channel-object / https://docs.discord.com/developers/resources/guild#create-guild-channel |
| 频道 topic | 0–1024 字符（forum/media 频道 0–4096） | https://docs.discord.com/developers/resources/channel#channel-object |
| 线程名 | 1–100 字符 | https://docs.discord.com/developers/resources/channel#start-thread-without-message |
| 慢速模式 | `rate_limit_per_user` 0–21600 秒；bot 与有 `BYPASS_SLOWMODE` 的用户不受影响 | https://docs.discord.com/developers/resources/channel#channel-object |
| 单次发消息请求体 | 最大 25 MiB | https://docs.discord.com/developers/resources/message#create-message-limitations |
| autocomplete 选项 | 最多 25 个 | https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-autocomplete |
| modal | `custom_id` 1–100 字符，title 最多 45 字符，组件 1–5 个 | https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-response-object-modal |
| slash 命令名 | 1–32 字符 | https://docs.discord.com/developers/interactions/application-commands#create-global-application-command |
| 全局命令创建限额 | 文档写明 "Commands that do not already exist will count toward daily application command create limits"（每日创建额度具体数值未在本文档中列出） | https://docs.discord.com/developers/interactions/application-commands#bulk-overwrite-global-application-commands |

### 5.1 全局命令注册

- `PUT /applications/{application_id}/commands`：Bulk Overwrite Global Application Commands，用命令数组整体覆盖该应用的全局命令列表，返回 200 与命令数组；文档警告这会覆盖**所有类型**的命令（slash / user / message）。[来源: https://docs.discord.com/developers/interactions/application-commands#bulk-overwrite-global-application-commands]
- `POST /applications/{application_id}/commands`：新建单个全局命令，同名会覆盖旧的。[来源: https://docs.discord.com/developers/interactions/application-commands#create-global-application-command]
- `PUT /applications/{application_id}/guilds/{guild_id}/commands`：按 guild 批量注册。[来源: https://docs.discord.com/developers/interactions/application-commands#bulk-overwrite-guild-application-commands]
- 文档写明：**guild 命令立即可用**（"New guild commands will be available in the guild immediately"）。[来源: https://docs.discord.com/developers/interactions/application-commands#create-guild-application-command]
- 全局命令的生效/传播时间：官方文档写的是 "Commands that do not already exist will count toward daily application command create limits"，**未在官方文档中找到**"全局命令最长需要 1 小时生效"之类的明确表述；社区常说的 1 小时传播时间在当前官方文档中没有出处。

### 5.2 速率限制与 429

- 文档写明：rate limit 应该**动态解析响应头**，不要硬编码。[来源: https://docs.discord.com/developers/topics/rate-limits]
- 响应头：[来源: https://docs.discord.com/developers/topics/rate-limits#header-format-rate-limit-header-examples]

  | 头 | 含义 |
  |---|---|
  | `X-RateLimit-Limit` | 该桶允许的请求数 |
  | `X-RateLimit-Remaining` | 剩余请求数 |
  | `X-RateLimit-Reset` | 重置时间（epoch 秒） |
  | `X-RateLimit-Reset-After` | 距重置的秒数（可带小数） |
  | `X-RateLimit-Bucket` | 限流桶标识，用于把共享限流的端点归组 |
  | `X-RateLimit-Global` | 仅 429 时出现，`true` 表示全局限流 |
  | `X-RateLimit-Scope` | 仅 429 时出现：`user` / `global` / `shared` |

- 429 响应体：`message`、`retry_after`（秒，float）、`global`（boolean）、可选 `code`；文档写明应依赖 `Retry-After` 头或 `retry_after` 字段决定何时重试。[来源: https://docs.discord.com/developers/topics/rate-limits#exceeding-a-rate-limit]
- 全局限流：所有 bot 最多 50 请求/秒；无 Authorization 头时按 IP 计。[来源: https://docs.discord.com/developers/topics/rate-limits#global-rate-limit]
- 文档写明：**interaction 端点不计入 bot 的全局限流**。[来源: https://docs.discord.com/developers/topics/rate-limits#global-rate-limit]
- 文档写明：invalid request 限额为 10,000 次 / 10 分钟（401/403/429 计入；`X-RateLimit-Scope: shared` 的 429 不计入）。[来源: https://docs.discord.com/developers/topics/rate-limits#invalid-request-limit-aka-cloudflare-bans]
- 文档写明：emoji 相关端点不遵循常规限流约定，可能出现配额不准和 429。[来源: https://docs.discord.com/developers/topics/rate-limits]

---

## 6. 线程

- 创建公开线程：`POST /channels/{channel_id}/threads`（Start Thread without Message）。body：[来源: https://docs.discord.com/developers/resources/channel#start-thread-without-message]

  | 字段 | 说明 |
  |---|---|
  | `name` | 线程名，1–100 字符 |
  | `auto_archive_duration?` | 60 / 1440 / 4320 / 10080 分钟 |
  | `type?` | 线程类型，`11` = `PUBLIC_THREAD`，`12` = `PRIVATE_THREAD`；文档写明目前默认 `PRIVATE_THREAD`，未来版本会改为必填 |
  | `invitable?` | 仅私有线程可用 |
  | `rate_limit_per_user?` | 0–21600 秒 |

  成功返回 channel 对象，触发 `THREAD_CREATE` 事件。
- 从已有消息创建线程：`POST /channels/{channel_id}/messages/{message_id}/threads`（Start Thread from Message）。[来源: https://docs.discord.com/developers/resources/channel#start-thread-from-message]
- 往线程里发消息：与普通频道完全一样，`POST /channels/{thread_id}/messages`，把线程 id 当作 `channel_id` 传。[来源: https://docs.discord.com/developers/resources/message#create-message]
- 线程内消息能不能 PATCH：能。线程就是 channel，消息端点的 `channel_id` 用线程 id，路径为 `PATCH /channels/{thread_id}/messages/{message_id}`；编辑权限规则与普通消息一致（作者可改 content/embeds/flags/components）。[来源: https://docs.discord.com/developers/resources/message#edit-message]
  - 推断：文档没有单列"线程内消息编辑"端点，因为线程复用同一套 message 端点。
- 线程权限（文档写明）：[来源: https://docs.discord.com/developers/topics/threads#permissions]
  - 线程一般继承父频道权限；
  - 线程专属权限位：`CREATE_PUBLIC_THREADS`、`CREATE_PRIVATE_THREADS`、`SEND_MESSAGES_IN_THREADS`；
  - **`SEND_MESSAGES` 在线程里无效**，必须有 `SEND_MESSAGES_IN_THREADS` 才能在线程发言；
  - 私有线程需被邀请或拥有 `MANAGE_THREADS`；
  - 文档写明公共线程「必须从已有消息创建」，但同时又提供了不带消息的创建端点并允许 `type = PUBLIC_THREAD`——这两处表述不一致，实现时以 `POST /channels/{id}/threads` + `type: 11` 为准。（依据文档推断的取舍）
- 编辑/删除线程：用现有的 `PATCH /channels/{channel_id}` / `DELETE /channels/{channel_id}`；删除需要 `MANAGE_THREADS`。[来源: https://docs.discord.com/developers/topics/threads#editing--deleting-threads]

---

## 7. 其它必须知道的

### 7.1 Base URL 与版本号

- Base URL 形式：`https://discord.com/api/v{version_number}`，省略版本号会走当前默认版本。[来源: https://docs.discord.com/developers/reference#api-versioning]
- 版本状态（文档写明）：`10` Available、`9` Available、`8`/`7`/`6` Deprecated、`5` 及以下 Discontinued（会返回 400）。[来源: https://docs.discord.com/developers/reference#api-versioning-api-versions]
- Gateway 侧文档示例用的是 `?v=10`。[来源: https://docs.discord.com/developers/events/gateway#connecting]
- 结论：写代码用 `v10`（当前主力版本），Gateway 用 `?v=10&encoding=json`。

### 7.2 鉴权与 User-Agent

- `Authorization: Bot <token>`（bot token）；`Authorization: Bearer <token>`（OAuth2 access token）。[来源: https://docs.discord.com/developers/reference#authentication]
- `User-Agent: DiscordBot ($url, $versionNumber)`，缺失可能被 Cloudflare 拦截。[来源: https://docs.discord.com/developers/reference#user-agent]
- `Content-Type` 必须合法，否则 `50035`。[来源: https://docs.discord.com/developers/reference#content-type]

### 7.3 bot token 与 application id 的区别

- 文档写明：bot 用户通过 OAuth2 API 被加入服务器；bot 有独立的一套限流；bot 不能加好友、不能进群聊。[来源: https://docs.discord.com/developers/topics/oauth2#bot-vs-user-accounts]
- application（应用）对象里 `id` 是应用 id，`bot` 字段是该应用对应的 bot 用户的 partial user 对象。[来源: https://docs.discord.com/developers/resources/application#application-object]
- 推断：bot token 是**凭据**，application id 是**标识符**；二者都由 Developer Portal 产生但用途不同——鉴权用 token，调用 `/applications/{application_id}/...`（注册命令、编辑 interaction 原消息）用 application id。
- 用 bot token 拿 application id：`GET /oauth2/applications/@me`（Get Current Bot Application Information），返回该 bot 的 application 对象；鉴权用 `Authorization: Bot <token>`。[来源: https://docs.discord.com/developers/topics/oauth2#get-current-bot-application-information]

### 7.4 其它

- Snowflake 是 Discord 的 ID 格式，文档有专门的 Snowflake 说明。[来源: https://docs.discord.com/developers/reference#snowflakes]
- 布尔 query 参数用 `true`/`false`/`1`/`0`；数组 query 参数重复同名 key。[来源: https://docs.discord.com/developers/reference#boolean-query-strings] [来源: https://docs.discord.com/developers/reference#array-query-strings]
- 上传文件用 `multipart/form-data`，非文件参数放 `payload_json`（JSON 字符串）。[来源: https://docs.discord.com/developers/reference#uploading-files]
- 判定当前用户在某频道的权限：`GET /guilds/{guild_id}/permissions/member/{user_id}`，返回字符串形式的计算后权限位。[来源: https://docs.discord.com/developers/resources/guild#get-guild-member-permissions]

---

## 8. 实现「读频道消息 → 变成事件 + 发卡片 + 按钮回填答案」时最容易踩的坑

1. **以为读消息需要 `MESSAGE_CONTENT`**：Gateway 收到的 `MESSAGE_CREATE` 里 `content`/`embeds`/`components` 在没开 `MESSAGE_CONTENT` 时是空的（@了 bot 的消息和 DM 除外）。而 `INTERACTION_CREATE` 本身不需要任何 intent。[来源: https://docs.discord.com/developers/events/gateway#message-content-intent]
2. **以为 `MESSAGE_CONTENT` 会影响 REST 拉历史**：文档只对 `Search Guild Messages` 明确标注了 `MESSAGE_CONTENT` 限制，`GET /channels/{id}/messages` 只写了 `VIEW_CHANNEL` + `READ_MESSAGE_HISTORY` 权限要求。**依据文档推断**：用 REST 补拉历史比依赖 Gateway 事件更稳。
3. **3 秒窗口**：interaction 必须在 3 秒内首次响应，否则 token 失效。耗时逻辑要先发 type 5（deferred），组件场景可用 type 6/7（用户看不到"加载中"）。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-callback]
4. **interaction token 只有 15 分钟有效**，不是 3 小时；超过就发不出 followup，只能重发新卡片。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#followup-messages]
5. **回填答案的两种改法选错路径**：交互场景要用 `PATCH /webhooks/{application_id}/{interaction_token}/messages/@original`（第一段是 application id），不是 `webhook_id`；普通 bot 消息要用 `PATCH /channels/{channel_id}/messages/{message_id}`，且只有原消息作者能改 `components`。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#followup-messages] [来源: https://docs.discord.com/developers/resources/message#edit-message]
6. **`custom_id` 必须 1–100 字符且同一条消息内唯一**；把状态（问题 ID、选项序号）编码进 `custom_id` 是官方推荐做法（"can be used flexibly to maintain state or pass through other important data"）。[来源: https://docs.discord.com/developers/components/reference#anatomy-of-a-component-custom-id]
7. **忘记心跳**：漏发心跳会被断连；收到心跳没收到 ACK 要主动用非 `1000`/`1001` 关闭码断开再 Resume；Resume 必须用 `resume_gateway_url` + `session_id` + `seq`，seq 错会收到 `4007`。[来源: https://docs.discord.com/developers/events/gateway#heartbeat-interval] [来源: https://docs.discord.com/developers/events/gateway#preparing-to-resume]
8. **IDENTIFY 一天 1000 次上限**（24 小时全局，RESUME 不计）：重连策略写错（例如每次断线都重新 Identify 而不尝试 Resume）很容易触顶，触顶会重置 bot token，需要所有者去 Developer Portal 更新。[来源: https://docs.discord.com/developers/events/gateway#identifying]
9. **privileged intent 没开 → 4014**，intents 位算错 → 4013，两者都不该盲目重连（官方 Reconnect 建议为 false）。[来源: https://docs.discord.com/developers/topics/opcodes-and-status-codes#gateway-gateway-close-event-codes]
10. **权限位拼接错误**：v8 起权限是字符串，不是数字；`MANAGE_CHANNELS` 建频道、`MANAGE_ROLES` 改权限覆盖，且覆盖里只能允许/拒绝自己拥有的权限。`SEND_MESSAGES` 在线程里无效，线程发言要 `SEND_MESSAGES_IN_THREADS`。[来源: https://docs.discord.com/developers/topics/permissions] [来源: https://docs.discord.com/developers/topics/threads#permissions]
11. **`GET /guilds/{id}/channels` 会漏频道**：没有 `VIEW_CHANNEL` 的频道直接不返回，建频道前要先确认权限。[来源: https://docs.discord.com/developers/resources/guild#get-guild-channels]
12. **429 处理**：不要硬编码限流；读 `X-RateLimit-Remaining`/`X-RateLimit-Reset-After`，429 时按 `retry_after`/`Retry-After` 退避。全局 50 req/s；interaction 端点不占全局限额（可以放心快速 ACK）；401/403/429 计入 10,000 次/10 分钟的 invalid request 限额。[来源: https://docs.discord.com/developers/topics/rate-limits]
13. **components V2 与 legacy 混用**：走 V2（`flags: 32768`）时 `content`/`embeds` 失效且编辑时必须清空这些字段（否则 400）；继续用 legacy 时顶层最多 5 个 action row、每行最多 5 个按钮。`IS_COMPONENTS_V2` 一旦设置不可撤销。[来源: https://docs.discord.com/developers/components/using-message-components] [来源: https://docs.discord.com/developers/components/reference#legacy-message-component-behavior] [来源: https://docs.discord.com/developers/resources/message#edit-message]
14. **webhook 发消息默认忽略 `components`**：必须加 `?with_components=true`；非本人创建的 webhook 只能用非交互式组件。[来源: https://docs.discord.com/developers/components/using-message-components] [来源: https://docs.discord.com/developers/resources/webhook#execute-webhook]
15. **DM 里没有 `member`**：斜杠命令在 DM 触发时只有 `user` 没有 `member`，解析用户身份要两处都兼容。[来源: https://docs.discord.com/developers/interactions/receiving-and-responding#interaction-object-interaction-structure]
16. **斜杠命令注册到全局会慢、注册到 guild 立即生效**：官方文档只保证 guild 命令立即可用，全局命令的传播时间官方未给出明确数值——**依据文档推断**，启动阶段应做「命令存在性检查 + 缺失才注册」，而不是每次启动全量 PUT。
17. **bot token 与 application id 混用**：`/applications/{application_id}/...` 系列要用 application id（可用 `GET /oauth2/applications/@me` 从 bot token 换取），鉴权头仍然是 bot token。[来源: https://docs.discord.com/developers/topics/oauth2#get-current-bot-application-information]

---

## 附：官方来源索引

| 主题 | 官方文档 |
|---|---|
| Gateway 总览、连接、心跳、Identify、Resume | https://docs.discord.com/developers/events/gateway |
| Gateway 事件与 Identify/Resume/Heartbeat payload | https://docs.discord.com/developers/events/gateway-events |
| Opcodes 与关闭码 | https://docs.discord.com/developers/topics/opcodes-and-status-codes |
| Intents / Privileged Intents / MESSAGE_CONTENT | https://docs.discord.com/developers/events/gateway#gateway-intents |
| 权限位表 | https://docs.discord.com/developers/topics/permissions |
| 限流 | https://docs.discord.com/developers/topics/rate-limits |
| 线程 | https://docs.discord.com/developers/topics/threads |
| Channel 资源、线程端点、频道权限、邀请 | https://docs.discord.com/developers/resources/channel |
| Message 资源、发/改消息、embed 限制 | https://docs.discord.com/developers/resources/message |
| Guild 资源、建频道/分类、频道列表 | https://docs.discord.com/developers/resources/guild |
| User 资源、GET /users/@me/guilds | https://docs.discord.com/developers/resources/user |
| Webhook 资源、执行/编辑 webhook 消息 | https://docs.discord.com/developers/resources/webhook |
| Application 资源 | https://docs.discord.com/developers/resources/application |
| Invite 资源 | https://docs.discord.com/developers/resources/invite |
| Interaction 结构与响应 | https://docs.discord.com/developers/interactions/receiving-and-responding |
| 应用命令与注册端点 | https://docs.discord.com/developers/interactions/application-commands |
| 组件参考（按钮、action row、custom_id、样式） | https://docs.discord.com/developers/components/reference |
| 使用消息组件（V2 与 legacy） | https://docs.discord.com/developers/components/using-message-components |
| 参考（版本、鉴权、User-Agent、上传） | https://docs.discord.com/developers/reference |
| OAuth2（bot vs user、GET /oauth2/applications/@me） | https://docs.discord.com/developers/topics/oauth2 |
