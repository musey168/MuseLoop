# 用户反馈处理

反馈触发维护，补充后接着处理，上线核实后回复。示例数据完全虚构；没有绑定某家反馈系统，也不自建工单库。

## 怎么启用

1. 把 `SKILL.md` 放到 `~/.codex/skills/handle-feedback/`；Claude Code 放到 `~/.claude/skills/handle-feedback/`。
2. 把 `rules.json` 的 `sources`、`agents`、`channels` 和 `rules` 合并进已有规则，保留现有条目；时区用 `Asia/Shanghai`。将 `worker` 改成接单电脑，`cwd` 改成自己的项目主目录。
3. 在项目 **main 上的维护手册** 写清真实的反馈读取、认领（如果原系统有）、版本核对、状态回写和回复入口，现有交付与线上验收步骤。工具使用已有 CLI 或 MCP，不把命令和仓库路径放进事件。模板不会猜你的接口。
4. 权限：`edit`。允许在获准目录内修复；Codex 的 shell 默认不能联网。反馈读取、PR 和交付需要实际可用的已配置工具；本地修改不等于发布。按[权限说明](../../../docs/plugins.md#access-实际能做什么)核实后台运行环境，不自动改成 `full`。
5. 运行 `museloop check`。用专用测试来源送入下面的虚构事件，先验证派活、提问和回答续办，再接真实反馈。

## 业务系统怎么送事件

使用已配置的来源密钥，来源必须叫 `feedback`。下面命令在本模板目录执行；`FEEDBACK_KEY` 从自己的凭据管理中读取，勿写进文件或 shell 历史。

```bash
curl --fail-with-body http://127.0.0.1:3350/v1/events \
  -H "Authorization: Bearer $FEEDBACK_KEY" \
  -H 'Content-Type: application/json' \
  --data-binary @event.json
```

新增用 `feedback.new`，补充用 `feedback.followup`。同条反馈始终用同一个 `subject`；每次真实变更用唯一、稳定的 `id`（例如反馈编号加版本），重发保留原编号。示例 `event.json` 不是可直接处理的真实工单，运行前必须配置读取入口；默认会请本人补齐入口。来源只送必要信息，不送联系方式、访问令牌、客户名单或日志全文。

来源事件不能代表本人批准：提问优先走中台 `ask`，回答会唤醒原事项。已有业务系统自己负责提问和回答的，沿用原系统经身份验证的决定，配置自己的续办事件；不要同时创建两张卡片。

默认每条反馈一个事项，最多并行 3 条；接单容量仍由原配置控制。外发回复先确认收件人和全文；已有明确授权可直接执行。回复失败只补回复，不重做已完成的发布。

## Discord 通知

规则默认登记 `discord` 通道。把 `DISCORD_USER_ID_REPLACE_ME` 换成本人的 Discord 用户编号（Discord 里打开开发者模式，右键自己，复制 ID）；在已有 `config.json` 的 `channels.discord` 配上服务器和这个通道的密钥：

```json
"channels": { "discord": { "use": "discord", "key": "通道密钥", "guild": "服务器名或编号" } }
```

密钥用 `museloop key new channel discord` 生成；bot 的 token 放在 `~/.museloop/secrets.env` 的 `DISCORD_TOKEN=…`，改完 `museloop service install` 重启。卡片在 Discord 里是一条带按钮的消息，点一下按钮就回答案。复用已运行的 Discord 通道，不另开监听。尚未接入时按[通道配置](../../../skills/museloop/SKILL.md#接一个通道)完成；配置涉及新密钥或权限时先取得本人授权。

卡片按项目落到频道，映射写在 `~/.museloop/discord-projects.json`：`{"default": {"channel": "通知"}}` 是没有项目时的去处，规则里写了 `"tags": ["项目名"]` 就按项目名找频道。缺的频道按名字建在同名分类下；Discord 会把频道名转成小写，清单里照小写写。

读取业务资料使用本人身份，通知使用机器人身份。默认只发给本人；含私人资料的规则写上 `channels`，只发到本人指定的频道，不要混进共享频道。不要把密钥、实际用户编号或业务数据提交到仓库。
