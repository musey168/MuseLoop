# 外部工具集成

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

museloop 技能遵循通用的 [SKILL.md](https://github.com/anthropics/skills) 格式。任何读取该格式的 LLM 运行环境都可以直接消费 museloop 技能——无需转换。

任何能加载 SKILL.md 文件的工具都能消费这些技能。下文以 [OpenClaw](https://github.com/openclaw/openclaw) 和 [Hermes Agent](https://github.com/NousResearch/hermes-agent) 作为示例；同样的做法适用于任何兼容的运行环境。

## 这带来了什么

通过把 `museloop-session-management` 技能添加到外部工具，该工具中的 agent 便可通过 shell 命令编排 museloop 会话——启动 supervisor agent、发送任务、收集结果，全程无需离开它自己的聊天循环。配套的 `museloop-session-liveness` 技能教会同一个 agent 在报告进度之前如何确认会话确实存活。

该 agent 可以：

- **启动一个 museloop 会话**，指定特定的 agent profile 和初始任务
- **同步发送工作**——阻塞直到 museloop agent 完成并就地返回结果
- **异步发送工作**——发出任务后继续，稍后回来检查状态
- **监控会话**——列出活动会话、检查 worker 状态、获取输出
- **验证存活**——用终端输出印证上报的状态，并识别 provider 已经退出的会话
- **关闭会话**——完成后进行清理

这让任何兼容 SKILL.md 的工具都成为 museloop 多 agent 系统的编排客户端。

## 前置条件

- 已安装并初始化 museloop（`museloop init`）
- 正在运行 `museloop-server`（`museloop-server`）
- 目标工具已安装，并有可写的技能目录
- 共享文件系统（符号链接要求两者在同一台机器上）

## 配置

### 方案 A：符号链接（推荐）

```bash
# Replace TARGET_SKILLS with your tool's skill directory
TARGET_SKILLS=~/.openclaw/workspace/skills          # OpenClaw example
# TARGET_SKILLS=~/.hermes/skills/museloop   # Hermes Agent example
mkdir -p "$TARGET_SKILLS"

# Symlink the session management skill and its liveness companion
for skill in museloop-session-management museloop-session-liveness; do
  ln -sf ~/.aws/museloop/skills/"$skill" "$TARGET_SKILLS/$skill"
done
```

每个技能都是一个自包含的 `<skill-name>/SKILL.md` 文件夹，这正是两个宿主所期望的布局：OpenClaw 在其技能目录下平铺加载它们，而 Hermes Agent 把同样的文件夹嵌套在某个分类目录下。

符号链接会随 museloop 升级自动保持同步。

### 方案 B：让工具指向 museloop 的技能目录

有些工具可以从额外目录加载技能，而无需复制或符号链接。对于 OpenClaw，在 `~/.openclaw/openclaw.json` 中把 museloop 的技能存储添加为一个额外的技能根目录：

```json5
{
  skills: {
    load: {
      extraDirs: ["~/.aws/museloop/skills"]
    }
  }
}
```

这样无需任何文件操作，就能让 OpenClaw agent 看到所有 museloop 技能。

### 方案 C：让 agent 自行安装

如果外部工具的 agent 具备文件系统访问权限，直接告诉它安装该技能：

> Install the skill from ~/.aws/museloop/skills/museloop-session-management into your skills directory

agent 会读取 SKILL.md，把该文件夹复制进自己的工作区，并使其在后续会话中可用。

具体到 Hermes Agent，agent 可以把每个技能注册到某个分类目录下，从而产生 `~/.hermes/skills/museloop/<skill-name>/`：

```python
from pathlib import Path

for skill in ("museloop-session-management", "museloop-session-liveness"):
    source = Path(f"~/.aws/museloop/skills/{skill}/SKILL.md").expanduser()
    skill_manage(
        action="create",
        name=skill,
        category="museloop",
        content=source.read_text(),
    )
```

注意，方案 C 会创建一份副本，这份副本会在 museloop 升级后过期——当有共享文件系统可用时，优先选择方案 A（符号链接）。

## 范围

这只赋予外部 agent **知识**，让它知道如何通过 `museloop session` shell 命令驱动 museloop。它并不会把 museloop 添加为一个实时的 MCP server——agent 调用的是 shell 命令，而非 MCP 工具。如果需要直接的 MCP 访问，请改为把 `museloop-ops-mcp-server` 加入目标工具的 MCP 配置。

## 相关

- [Skills reference](skills.md) —— 编写、CLI 命令、provider 投递
- [Control Planes](control-planes.md) —— 在 CLI、MCP 与 Web UI 界面之间做选择
