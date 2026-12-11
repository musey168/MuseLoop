---
name: museloop-provider
description: 为 museloop 新建一个 CLI agent provider。用户想接入一个新的 CLI 类 AI agent
  （例如某个新的编码助手 CLI）、集成新 provider，或者搭一个 provider 实现的骨架时使用。用户
  询问 provider 架构、该改哪些文件、provider 在 museloop 里怎么工作的时候也用本技能。
---

# museloop provider 编写指南

这份指南说明怎样为 museloop 新建一个 CLI agent provider。"provider"是一个适配器，让 museloop
能通过 tmux 与某个具体的 CLI 类 AI agent 交互。

## 你要做的东西

provider 在 museloop 的统一接口和某个具体 CLI 工具的终端输出之间做翻译。它需要：

1. **启动**该 CLI 工具，用正确的参数放进 tmux 窗口
2. **识别状态**，方式是解析终端输出（IDLE、PROCESSING、COMPLETED、ERROR、WAITING_USER_ANSWER）
3. **提取回复**，从 agent 结束后终端缓冲区里取出内容
4. **清理**，在终端被删除时收尾

## 开始之前

收集目标 CLI 的这些信息：

- 用什么命令启动它？（例如 `claude`、`kiro-cli chat`、`codex`）
- 空闲提示长什么样？（例如 `> `、`❯ `、`ask a question`）
- 处理中的状态长什么样？（例如转圈字符、"Thinking..."）
- 回复怎么排版？（例如前面带 `⏺`、装在方框里、纯文本）
- 它支持 `--dangerously-skip-permissions` 之类的参数吗？
- 它有 REPL 模式，还是单次执行？
- 它怎么接 MCP server？（CLI 参数、配置文件、agent JSON）
- 它用 alt-screen（全屏 TUI）还是 scrollback（行内输出）？这会从根本上改变状态识别逻辑——见第 16 条经验
- 退出命令是什么？（`/exit`、`/quit`、Ctrl+C）

## 分步实现

### 第 1 步：加入 ProviderType 枚举

文件：`src/museloop/models/provider.py`

```python
class ProviderType(str, Enum):
    # ... existing providers ...
    NEW_CLI = "new_cli"
```

这个值字符串到处都在用——API 请求、数据库、配置。都用 snake_case。

### 第 2 步：写 provider 类

文件：`src/museloop/providers/new_cli.py`

完整带注释的模板见 `references/provider-template.md`。关键部分：

**正则模式**——定义在模块层级，不要放在方法里。你需要这些模式：
- 剥离 ANSI 码（复用 `r"\x1b\[[0-9;]*m"`）
- 空闲提示识别（等待输入时的提示长什么样）
- 处理中识别（转圈、"Thinking..."、进度指示）
- 回复标记（agent 回复怎么开头——例如 Claude Code 的 `⏺`）
- 权限/确认提示（如果 CLI 会问 Y/n）

**状态识别优先级**——`get_status()` 里的顺序很关键。重要的"缓冲区陈旧"经验见
`references/lessons-learnt.md`。推荐写法：

```
1. Strip ANSI codes from terminal output
2. Check WAITING_USER_ANSWER first (permission prompts need immediate attention)
3. Check COMPLETED (response marker + idle prompt both present in recent lines)
4. Check IDLE (just idle prompt, no response marker)
5. Check PROCESSING (spinner/thinking indicator in recent lines only)
6. Default to ERROR
```

**消息提取**——在终端输出里找到最后一个回复边界，提取它和下一个提示之间的全部内容。最终提取出的
文本一定要剥掉 ANSI 码。

### 第 3 步：在 ProviderManager 里注册

文件：`src/museloop/providers/manager.py`

加上 import 和 elif 分支：

```python
from museloop.providers.new_cli import NewCliProvider

# In create_provider():
elif provider_type == ProviderType.NEW_CLI.value:
    provider = NewCliProvider(
        terminal_id, tmux_session, tmux_window, agent_profile, allowed_tools
    )
```

### 第 4 步：加入 PROVIDERS_REQUIRING_WORKSPACE_ACCESS

文件：`src/museloop/cli/commands/launch.py`

如果该 provider 会执行代码或访问文件系统，把它加进去：

```python
PROVIDERS_REQUIRING_WORKSPACE_ACCESS = {
    # ... existing ...
    "new_cli",
}
```

### 第 5 步：工具限制的落地

这是两个独立的问题，答案分两处记录。完整背景见 `docs/tool-restrictions.md`。

**museloop 怎么下发策略**（三种机制之一）：

- **CLI 参数**（例如 Claude Code 的 `--disallowedTools`、Copilot CLI 的 `--deny-tool`、Grok 的
  `--allow`/`--deny`）：把 provider 加到 `src/museloop/utils/tool_mapping.py` 的
  `TOOL_MAPPING` 里，把 museloop 的说法翻译成该 CLI 原生的工具名。
- **agent 文件**（例如 Kiro CLI、OpenCode CLI）：museloop 在安装时把 `allowedTools` 按自己的说法
  或该 CLI 的权限 schema 写进 agent 文件。不需要 `TOOL_MAPPING` 条目。
- **系统提示**（例如 Kimi CLI、Codex）：museloop 把限制说明前置到系统提示里。不需要
  `TOOL_MAPPING` 条目。

**CLI 之后是否真的执行**是另一回事，按 provider 记录在 `src/museloop/utils/enforcement.py`
（`native`、`prompt`、`none`），并在启动闸门上展示给操作者。机制本身不决定结果：OpenCode 会
执行 agent 文件里的权限块（`native`，在安装时生效）；而 Kiro 是以 `--trust-all-tools` 启动并配
`tools: ["*"]`，它的 `allowedTools` 只是压掉审批提示（`none`）。新增一个 provider，意味着既要
加它的下发代码，也要加它的 `PROVIDER_ENFORCEMENT` 行；在 `test/test_enforcement_tables.py`
恢复绿之前，文档表格和代码对不上。

只有当该 CLI 有自己的、且与 museloop 说法不同的原生工具名时，才需要加 `TOOL_MAPPING` 条目。

### 第 6 步：处理启动提示

很多 CLI 首次启动时会连着弹几个提示（工作区信任、权限绕过、接受条款）。用轮询循环在
`initialize()` 或专门的 `_handle_startup_prompts()` 方法里处理这些提示——不要只检查一次。
稳定化循环的写法见 `references/lessons-learnt.md` #17。另外也要考虑 shell 预热（#14）和
TERM 变量兼容性（#15）。

### 第 7 步：写单元测试

文件：`test/providers/test_new_cli_unit.py`

完整的测试结构见 `references/test-guide.md`。最低覆盖要求：

1. **初始化**——成功启动、shell 超时、CLI 超时、agent profile
2. **状态识别**——IDLE、PROCESSING、COMPLETED、WAITING_USER_ANSWER、ERROR、空输出
3. **消息提取**——正常提取、边界情况、错误处理
4. **正则模式**——验证每个模式都能匹配预期的终端输出
5. **边界情况**——ANSI 码、Unicode、超长输出、多条回复

用 `unittest.mock.patch` 把 `tmux_client` 打桩。夹具文件放在 `test/providers/fixtures/`。

### 第 8 步：写 e2e 测试

在已有的 e2e 测试文件里加测试类，并在 `test/e2e/conftest.py` 里加一个夹具。要加的 e2e 测试类
完整清单见 `references/test-guide.md`。

### 第 9 步：用 assign + handoff 编排做验证

这是多 agent e2e 测试的标准做法。它同时覆盖 assign（非阻塞）、handoff（阻塞）、send_message
（异步收件箱），以及并发负载下的状态识别。用 `examples/assign/` 下的 profile：

```bash
museloop install examples/assign/data_analyst.md
museloop install examples/assign/report_generator.md
museloop install examples/assign/analysis_supervisor.md
museloop launch --agents analysis_supervisor --provider new_cli --auto-approve
```

**测试流程：** 监督者并行 assign 3 个 data_analyst worker，再 handoff 1 个 report_generator
（阻塞）→ analyst 用 send_message 把结果发回监督者 → 监督者把模板和结果合成最终报告。

任何一步失败都这样排查：
- **assign 失败：** 状态识别没在 analyst 结束后认出 IDLE，或者按目录的锁冲突（见第 19 条经验）
- **handoff 超时：** 没认出 COMPLETED——查陈旧缓冲区（第 1 条）或 alt-screen 识别（第 16 条）
- **send_message 没投递：** 监督者没进入 IDLE 状态，消息投递被阻塞——查启动提示循环（第 17 条）
- **并发失败：** 共享配置文件里的竞态（第 19 条）或 TERM 环境变量问题（第 15 条）

自动化版本见 `test/e2e/test_assign.py`。参考：https://github.com/musey168/museloop/tree/feature/kimi-cli/examples/assign

### 第 10 步：写文档

建 `docs/new-cli.md`，写清前置条件、启动示例、agent profile 格式、已知限制和排障方法。更新
`README.md` 的 provider 表格，并加一条 `changelog.d/<PR>.Added.md` 记录。

## 文件清单

provider 完成后，确认下面这些文件都动过：

- [ ] `src/museloop/models/provider.py`——ProviderType 枚举
- [ ] `src/museloop/providers/new_cli.py`——provider 类
- [ ] `src/museloop/providers/manager.py`——import 加 elif 分支
- [ ] `src/museloop/cli/commands/launch.py`——PROVIDERS_REQUIRING_WORKSPACE_ACCESS
- [ ] `src/museloop/utils/tool_mapping.py`——TOOL_MAPPING（只有 CLI 需要翻译时才加）
- [ ] `test/providers/test_new_cli_unit.py`——单元测试
- [ ] `test/providers/fixtures/new_cli_*.txt`——测试夹具
- [ ] `test/e2e/conftest.py`——require_new_cli 夹具
- [ ] `test/e2e/test_*.py`——E2E 测试类
- [ ] `docs/new-cli.md`——provider 文档
- [ ] `README.md`——provider 表格
- [ ] `changelog.d/<PR>.Added.md`——一行的新 provider 条目
