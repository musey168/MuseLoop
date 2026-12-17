# MuseLoop

MuseLoop —— 基于 CAO 的多智能体编排：conductor 调度 + codex 工人 + herdr-core 执行层。

## 分支策略

| 分支 | 用途 |
| --- | --- |
| `dev` | 开发分支，默认分支，日常改动进这里 |
| `stable` | 稳定发布分支，只接受经过验证的合并；发版时在此打 tag |

## 配套资产

- CAO 配置：`~/.aws/cli-agent-orchestrator/`
- 执行层：herdr-core (`hc`)，CAO 后端 `terminal.backend=herdr-app`
- 工人：codex CLI；调度角色：CAO profile（code_supervisor / developer / reviewer / memory_manager / retrospector / workflow_scout）
