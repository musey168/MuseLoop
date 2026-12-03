# 每日早报

## 解决什么
每天早上整理当前目录的笔记和提交，写到 `briefs/YYYY-MM-DD.md`，不用联网。

## 怎么启用
把本目录的 `SKILL.md` 复制到 `~/.codex/skills/morning-brief/`；Claude Code 用 `~/.claude/skills/morning-brief/`。
把 `rules.json` 的 `agents`、`channels`、`rules` 并进 `~/.museloop/rules.json`，然后检查：
```bash
museloop check
```
规则几秒内生效；把 cron 临时设成 `* * * * *` 可在一分钟内试跑。

## 要改哪几处
- `worker` 换成 `museloop status` 显示的接单电脑；`use` 选 `codex` 或 `claude`。
- `cwd` 换成已有的笔记目录；`cron` 是当地时间，默认每天八点。
- 权限：`edit`。两种插件都能读本地资料、写早报；不需要联网或任意 shell 命令，见[权限说明](../../../docs/plugins.md#access-实际能做什么)。

## Discord 通知

规则默认登记 `discord` 通道。把 `DISCORD_USER_ID_REPLACE_ME` 换成本人的 Discord 用户编号；在已有 `config.json` 的 `channels.discord` 配上服务器和这个通道的密钥：

```json
"channels": { "discord": { "use": "discord", "key": "通道密钥", "guild": "服务器名或编号" } }
```

密钥用 `museloop key new channel discord` 生成；bot 的 token 放在 `~/.museloop/secrets.env` 的 `DISCORD_TOKEN=…`，改完 `museloop service install` 重启。卡片在 Discord 里是一条带按钮的消息，点一下按钮就回答案。频道映射写在 `~/.museloop/discord-projects.json`，没有项目时卡片进 `default` 指的频道。
