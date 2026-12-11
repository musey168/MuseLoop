# GitHub Copilot CLI provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概览

Copilot provider 让 museloop 能在 tmux 管理的会话中运行 **GitHub Copilot CLI**。

本 provider 面向当前的 Copilot CLI 表面（最新版本），不包含旧版兼容回退。

## 快速开始

### 前置条件

1. **GitHub Copilot 访问权限**，且已成功执行 `copilot login`
2. 已安装 **Copilot CLI**（`copilot` 命令可用）
3. 已安装 **tmux**

```bash
# Install Copilot CLI
npm install -g @github/copilot

# Authenticate
copilot login

# Verify
copilot --version
copilot --help
```

### 在 museloop 中使用 Copilot provider

```bash
# Start museloop server
museloop-server

# Install museloop agent profile into Copilot's agents directory
museloop install examples/assign/data_analyst.md --provider copilot_cli

# Launch Copilot-backed terminal
museloop launch --agents data_analyst --provider copilot_cli
```

通过 HTTP API：

```bash
curl -X POST "http://localhost:9889/sessions?provider=copilot_cli&agent_profile=developer"
```

## 功能

### 状态检测

该 provider 检测：

- **IDLE**：可见 Copilot 提示符，没有待处理的回复
- **PROCESSING**：还没有空闲提示符 / 仍在运行
- **WAITING_USER_ANSWER**：可见信任 / 确认提示
- **COMPLETED**：出现了回复且提示符回来了
- **ERROR**：检测到明确的错误输出

信任处理在 `initialize()` 中完成。`get_status()` 是只读的。

信任对话框被关掉后，基于光标寻址的 FIFO 重绘会让监控器缓存的状态停留在
`WAITING_USER_ANSWER`，尽管渲染出来的窗格其实已经空闲。Copilot 对这个过期的等待状态
启用了刷新窗格恢复。恢复要求输出缓冲区安静、连续两次窗格分类一致，
并且有当前世代的证据；仍在显示的批准对话框依旧算等待。

Copilot v1.0.95 被观察到同时存在两种 composer：分隔线之间的 `❯` composer，
以及空的重框 composer（`╻▄▄…`、`┃`、`╹▀▀…`）。检测器接受这两种已捕获的布局，
与页脚显示的是哪种模式无关。对于重框，还要求边框匹配、内部为空，
并出现紧随其后的 Copilot 提示条；正在执行以及信任 / 批准指示仍然会阻止就绪判定。
普通的 `capture-pane` 快照会保留可见的框字符，但会丢掉颜色和终端协商序列，
所以它无法说明 Copilot 为什么选中了某一种布局。

### 消息提取

`GET /terminals/{terminal_id}/output?mode=last` 通过以下方式提取最后一条助手消息：

1. 找到最后一行用户提示符之后的输出
2. 裁掉尾部的提示符 / 页脚行
3. 回退到按助手前缀提取

### 与智能体 profile 的集成

Copilot provider 现在遵循与其他 provider 相同的分工：

- `museloop install --provider copilot_cli` 会把 `<name>.agent.md` 写进 `~/.copilot/agents`
- provider 启动时直接传 `--agent <name>`
- provider 不再生成运行时的智能体 markdown 文件

这样 provider 逻辑保持很薄，profile 的实体化挪到安装期完成。

### MCP 集成

museloop 在运行时通过以下方式注入 `museloop-mcp-server`：

- `--additional-mcp-config <json>`

实现：

- 添加 `museloop-mcp-server`，带上 `MUSELOOP_TERMINAL_ID`
- 把工作流步骤身份、`MUSELOOP_WORKFLOW_RUN_ID` 和 `MUSELOOP_WORKFLOW_STEP_ID`
  以 `${VAR:-}` 占位符的形式传下去。Copilot 只给 stdio MCP server `PATH`
  和少数几个平台变量，并由它自己的环境展开这些占位符。没有它们，
  `workflow_return` 就找不到结构化工作流步骤对应的那个步骤。
- 把合并后的 MCP 载荷以内联 JSON 传入

不带 `web_fetch` 的授权还会加上 `--disable-builtin-mcps` 和
`--disable-mcp-server computer-use`。Copilot 的 `url` 规则以及
`--excluded-tools web_fetch` 标志（带 `execute_bash` 的授权改用这个标志，
好让它的 shell 保留 URL 访问能力）都管不到 MCP 工具，
而 Copilot 的内置 MCP server 能触达 GitHub、托管服务、浏览器或桌面。
当授权点名了其中某个（比如 `@github-mcp-server`）时，这些 server 也会被关掉；
把 `web_fetch` 加进授权就能保留它们。`--disable-builtin-mcps` 不覆盖 `computer-use`。
`museloop-mcp-server` 不是内置 server，所以保持开启。

### 智能体插件的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（已对照厂商自己的 MCP 文档核实，2026-09-16），
所以 museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动 server，
以此带上智能体插件声明的 `cwd`。`exec` 替换掉 shell，环境变量原样透传，
参数边界也保住了，因为每个参数仍是独立的 argv 元素。在没有 `/bin/sh` 的主机上，
这类 server 会被跳过并记 `mcp.cwd_unsupported`，而不是在错误的目录里启动。
完整的逐 provider 表格见 [智能体插件](agent-plugins.md)。

## 配置

### 必需的 Copilot CLI 标志

provider 期望你的 Copilot CLI 具备这些标志：

- `--agent`
- `--additional-mcp-config`
- `--allow-all`
- `--autopilot`
- `--deny-tool`、`--excluded-tools`、`--disable-builtin-mcps` 和 `--disable-mcp-server`，用于受限授权

当 `copilot --help` 里没有 `--additional-mcp-config` 时，museloop 会跳过 MCP 配置注入。
出现不认识的限制标志会中止启动。

### 命令形态

```bash
copilot --allow-all [--agent <name>] --config-dir ~/.copilot \
  --add-dir <cwd> --additional-mcp-config '{"mcpServers":{...}}' \
  [--excluded-tools web_fetch] [--deny-tool <tool> ...] \
  [--disable-builtin-mcps --disable-mcp-server computer-use] \
  --autopilot
```

### 环境变量

Copilot provider 目前没有 provider 专有的环境变量开关。

## 实现说明

- Provider 文件：`src/museloop/providers/copilot_cli.py`
- 退出命令：`/exit`
- 粘贴行为：单个回车（`paste_enter_count = 1`）

## 端到端测试

```bash
# Unit tests
uv run pytest test/providers/test_copilot_cli_unit.py -v
uv run pytest test/providers/test_provider_manager_unit.py -v

# Copilot E2E
uv run pytest -m e2e test/e2e/ -k copilot -v -o "addopts="
```

维护者要求的场景：

```bash
uv run pytest -m e2e test/e2e/test_assign.py::TestCopilotCliAssign::test_assign_data_analyst -v -o "addopts="
uv run pytest -m e2e test/e2e/test_assign.py::TestCopilotCliAssign::test_assign_report_generator -v -o "addopts="
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py::TestCopilotCliSupervisorOrchestration::test_supervisor_handoff -v -o "addopts="
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py::TestCopilotCliSupervisorOrchestration::test_supervisor_assign_and_handoff -v -o "addopts="
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py::TestCopilotCliSupervisorOrchestration::test_supervisor_assign_three_analysts -v -o "addopts="
```

## 故障排查

1. **Copilot 起不来**
   - 重新执行 `copilot login`
   - 确认 `copilot --version`
   - 确认 `copilot --help` 里有必需的标志

2. **智能体 profile 没生效**
   - 安装 profile：`museloop install <profile>.md --provider copilot_cli`
   - 用 `museloop launch --agents <agent-name> --provider copilot_cli` 启动

3. **MCP 工具缺失**
   - 确保当前环境里能解析到 `museloop-mcp-server`

4. **卡在 WAITING_USER_ANSWER**
   - 检查活动的 tmux 窗格有没有信任 / 确认提示，回答一次
