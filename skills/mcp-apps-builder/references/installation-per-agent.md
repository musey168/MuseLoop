# 逐 agent 安装说明

在各个受支持的 agent 上安装 MCP Apps 构建技能（`create-mcp-app`、`add-app-to-server`、
`migrate-oai-app`、`convert-web-app`）的展开说明。

## Claude Code（插件市场）

**技能目录：** `~/.claude/skills/`

```bash
# Via the plugin marketplace (recommended)
/plugin marketplace add modelcontextprotocol/ext-apps
/plugin install mcp-apps@modelcontextprotocol-ext-apps

# Verify
/plugin list   # should show mcp-apps@modelcontextprotocol-ext-apps
```

**手动方式：**
```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.claude/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.claude/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.claude/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.claude/skills/convert-web-app
```

**常见问题：**
- 装完找不到技能 → 重启 Claude Code 会话
- 插件市场不可用 → 用上面的手动复制方式

## Kiro CLI

**技能目录：** `~/.kiro/skills/`

```bash
# Via Vercel Skills CLI
npx skills add modelcontextprotocol/ext-apps

# Manual
git clone https://github.com/modelcontextprotocol/ext-apps.git
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.kiro/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.kiro/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.kiro/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.kiro/skills/convert-web-app
```

**验证：** 问 Kiro "what skills do you have?" —— 它应该列出四个 MCP Apps 技能。

## VS Code / GitHub Copilot

**技能目录：** `~/.copilot/skills/`

```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.copilot/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.copilot/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.copilot/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.copilot/skills/convert-web-app
```

**常见问题：**
- 技能没被加载 → 确认技能目录在 `~/.copilot/skills/`，而不是项目内的路径
- Copilot 忽略了技能 → 试一下显式引用："use the create-mcp-app skill"

## Gemini CLI

**技能目录：** `~/.gemini/skills/`

```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.gemini/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.gemini/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.gemini/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.gemini/skills/convert-web-app
```

**验证：** `ls ~/.gemini/skills/` 应该显示四个技能目录。

## Codex CLI

**技能目录：** `~/.codex/skills/`

```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.codex/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.codex/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.codex/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.codex/skills/convert-web-app
```

## Cursor

**技能目录：** `~/.cursor/skills/`

```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.cursor/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.cursor/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.cursor/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.cursor/skills/convert-web-app
```

## Goose

**技能目录：** `~/.config/goose/skills/`

```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.config/goose/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.config/goose/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.config/goose/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.config/goose/skills/convert-web-app
```

## OpenCode

**技能目录：** `~/.opencode/skills/`

```bash
cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.opencode/skills/create-mcp-app
cp -r ext-apps/plugins/mcp-apps/skills/add-app-to-server ~/.opencode/skills/add-app-to-server
cp -r ext-apps/plugins/mcp-apps/skills/migrate-oai-app ~/.opencode/skills/migrate-oai-app
cp -r ext-apps/plugins/mcp-apps/skills/convert-web-app ~/.opencode/skills/convert-web-app
```

## 通用：Vercel Skills CLI

适用于任何支持技能目录约定的 agent：

```bash
npx skills add modelcontextprotocol/ext-apps
```

它会克隆 ext-apps 仓库，并把技能复制到检测到的 agent 的技能目录里。

## 验证（所有 agent）

装完之后，问 agent 下面任意一句：
- "What skills do you have?"
- "Build an MCP App"（应该触发 `create-mcp-app`）
- "Add a UI to my MCP server"（应该触发 `add-app-to-server`）

如果 agent 找不到技能，检查：
1. 技能目录路径和该 agent 预期的位置一致
2. 每个技能目录里都有合法的 `SKILL.md` 文件
3. 安装之后重启过 agent 会话
