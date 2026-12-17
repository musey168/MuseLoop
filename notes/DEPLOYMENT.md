# CAO 部署记录（Desktop/museloop）

部署时间：2026-12-17　执行：pi 会话

## 已安装

| 组件 | 版本 | 位置 | 备注 |
|---|---|---|---|
| CAO | 2.5.5（PyPI wheel） | `~/.local/bin/{cao,cao-server,cao-mcp-server,cao-ops-mcp-server}` | `uv tool install cli-agent-orchestrator --python 3.14` |
| Python（uv 托管） | 3.14.10 | uv managed | 系统 brew 的 python3 / python3.12 / python3.15 对 uv 均报 "Broken Python installation"，故用 uv 自带 3.14 |
| 已装 profile | code_supervisor / developer / reviewer | `~/.aws/cli-agent-orchestrator/agent-context/*.md` | `cao install <name> --provider codex`；CAO 自带 6 个 built-in profile |
| herdr 接线 | machine `cao-local` → hc session `cao` | `~/.config/herdr-core/` | `hc machine add --via "sh -c" --name cao-local --session cao` |

**没有装**：tmux（herdr-app 后端不需要）、omp、Node（CAO Web UI 已打包在 wheel 内）。

## 关键配置

```json
// ~/.aws/cli-agent-orchestrator/settings.json
{ "terminal": { "backend": "herdr-app" } }
```

- CAO 的每个终端 = hc 的一个终端，落在 hc session `cao`（与你日常用的 `default` session 是两套，互不干扰）
- 状态用 hc 原生事件（idle/done/blocked），不靠正则轮询
- herdr-app 里显示 CAO 终端：CAO 的 core 已注册为机器 `cao-local`

## 验证结果

```
GET /health → 200
{
  "status": "ok", "version": "2.5.5",
  "terminal_backend": "herdr-app",
  "components": { "cao": "ok", "herdr-core": "ok", "herdr": "unavailable", "claude": "unavailable" }
}
```

冒烟测试：`cao launch --agents developer --provider codex --auto-approve`
→ session `cao-650c7fc5` / terminal `developer-7576` / hc 地址 `cao-local/t1`，agent=codex，status=idle
→ 链路 **CAO → herdr-app 后端 → hc session `cao` → codex CLI** 打通；测试后已 `cao shutdown`

Web UI：`http://localhost:9889` → HTTP 200
常驻内存：cao-server **59MB**（对照 paseo 全家 630MB）

## 日常命令

```bash
cao --help                          # 总入口
cao profile list                    # 看 profile（含来源）
cao install <name> --provider codex # 安装/覆盖 profile
cao launch --agents developer --provider codex --auto-approve
cao session list                    # 看会话
cao session status <session> --workers
cao shutdown --session <name>
cao-server                          # 起服务（本次后台日志：logs/cao-server.log）
curl -sf http://localhost:9889/health
```

## 「profile / 回执契约 / TASKS.md 要不要自己开发」的答案

**都不需要开发代码，都是配置 + 文案。**

1. **profile**：CAO 内置 6 个现成的（code_supervisor / developer / reviewer / memory_manager / retrospector / workflow_scout），
   `cao install` 就能用；要改行为就在本地 `agent-store/` 放同名 Markdown 覆盖 built-in。
   profile = YAML frontmatter（`name` / `provider` / `model` / `role` / `mcpServers` / 工具白名单）+ 正文（角色说明）。
   工具权限用 `role` 与 `docs/tool-restrictions.md` 的白名单机制（codex provider 是 prompt-only 提示、不强制拦截）。
2. **回执契约**：**传输层已内置**——`assign`（异步派活）/ `handoff`（同步等结果）/ `send_message`（回调）/ inbox 空闲投递 /
   `CAO_TERMINAL_ID` 自动注入 / `answer_user_prompt`（回答工人提问）。**只有"回执长什么样"是文案**：写进 profile 正文即可。
3. **TASKS.md**：CAO **没有**这个文件概念（它是自定义约定，零开发，一个 Markdown）。
   想用内置能力替代：CAO memory（5 个 scope、Markdown wiki、自动注入 `<cao-memory>`）+ 内置 `memory_manager` / `retrospector` 两个角色
   （一个策展记忆注入、一个复盘蒸馏成长期教训）——这正是治"忘事/跑题"的现成机制。
   建议：任务级实时账本仍用 TASKS.md（简单可见），跨会话经验交给 memory + retrospector。

## 待办

- [ ] 卸载 paseo（当前仍常驻 ~630MB / 10.4G；`~/.paseo/worktrees` 7.5G 是真实代码，需先 `git worktree remove` 正规清理）
- [ ] profile 定制：supervisor 规约（只委派不写码、每步回写 TASKS.md）、developer 回执格式、reviewer 放行标准
- [ ] 每任务 worktree 命名约定与创建脚本
- [ ] Phase 0 基线测量（paseo 同任务耗时/token/编排占比），作为验收 A9 对照
- [ ] codex 工人模型档位：当前 `~/.codex/config.toml` 为 `MiniMax-M3.1-Flash`，可按效果需要切 `MiniMax-M4`
- [ ] `~/.codex/config.toml` 里 minimax key 为明文硬编码，建议改为环境变量引用并轮换
