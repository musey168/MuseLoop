# 网站巡检与异常排查

外部机器检查网站，故障交维护 Agent，恢复后收尾。每 5 分钟运行固定脚本；正常时不调用模型，异常持续时不重复派活或发通知，恢复时更新原卡片。

## 怎么启用

1. 把本目录复制到 `~/.museloop/work/website-watch/`，目录仅本人可读。运行检查脚本的电脑要在被检查服务之外，避免服务器停了连巡检也一起停。
2. 把 `SKILL.md` 放到 `~/.codex/skills/website-watch/`；Claude Code 放到 `~/.claude/skills/website-watch/`。
3. 合并 `rules.json` 的 `sources`、`agents`、`channels` 和 `rules`。两处 `worker` 改成接单电脑；检查规则的 `cwd` 指向复制的模板目录，排查规则的 `cwd` 指向自己的代码目录。时区用 `Asia/Shanghai`。
4. 修改 `site.json`：填写自己的站点编号、名称、健康 URL 和响应必须包含的文字。示例域名只是占位，不能作为验收目标。地址不带账号密码、查询参数或片段；需要鉴权的健康接口应先按自己的项目约定改检查脚本。
5. 权限：`read`。维护 Agent 默认只读本地代码；HTTP 请求由固定检查脚本完成。要查线上日志或执行已批准动作，需要在项目 main 的维护手册登记已有工具，不能从事件里取得命令。
6. 运行 `museloop check`，再在专用测试中台接一个本地假 HTTP 服务，验证异常、持续异常、恢复。不要拿真实网站停服来测试。

## 检查口径

成功必须同时满足 HTTP 200 和包含 `contains` 指定的非空文字。不跟随跳转；连接、读取超时（20 秒）或内容不符都记为异常，不输出响应正文。这个例子首次失败就报告；不沿用内部监控的“连续三次”计数，以免模板另维护一套状态。若网站已有成熟的告警去抖，应直接把其告警作为事件接入。

未恢复的异常保存在中台的问题通知卡片中。脚本只核对当前站点对应的卡片；卡片还开着就不重发，恢复时结案并发 `site.recovered` 事件让维护 Agent 核对剩余事项。**不要提前点“已处理”关闭仍未恢复的异常卡片**：手动关闭表示这次提醒已处理，下一次检查仍失败会再次报告。同一检查组只用于这一个站点，名称保持稳定；多站点各使用独立的来源、规则名、group 和站点编号；每套的 `emits.source` 必须只对应本站处理规则的 `when.source`，避免把其他网站的告警派到错误项目。

HTTP 恢复不代表浏览器或所有业务功能通过。需要本人恢复网页连接、登录或权限时，维护 Agent 用 `ask` 留下待办；这一轮结束，不反复重跑业务。

## Discord 通知

规则默认登记 `discord` 通道。把 `DISCORD_USER_ID_REPLACE_ME` 换成本人的 Discord 用户编号（Discord 里打开开发者模式，右键自己，复制 ID）；在已有 `config.json` 的 `channels.discord` 配上服务器和这个通道的密钥：

```json
"channels": { "discord": { "use": "discord", "key": "通道密钥", "guild": "服务器名或编号" } }
```

密钥用 `museloop key new channel discord` 生成；bot 的 token 放在 `~/.museloop/secrets.env` 的 `DISCORD_TOKEN=…`，改完 `museloop service install` 重启。卡片在 Discord 里是一条带按钮的消息，点一下按钮就回答案。复用已运行的 Discord 通道，不另开监听。尚未接入时按[通道配置](../../../skills/museloop/SKILL.md#接一个通道)完成；配置涉及新密钥或权限时先取得本人授权。

卡片按项目落到频道，映射写在 `~/.museloop/discord-projects.json`：`{"default": {"channel": "通知"}}` 是没有项目时的去处，规则里写了 `"tags": ["项目名"]` 就按项目名找频道。缺的频道按名字建在同名分类下；Discord 会把频道名转成小写，清单里照小写写。

读取业务资料使用本人身份，通知使用机器人身份。默认只发给本人；含私人资料的规则写上 `channels`，只发到本人指定的频道，不要混进共享频道。不要把密钥、实际用户编号或业务数据提交到仓库。
